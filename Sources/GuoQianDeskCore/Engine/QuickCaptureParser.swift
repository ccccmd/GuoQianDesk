import Foundation

/// 一句话自然语言快速添加解析器（1:1 严格对齐 `shared/capture.ts` 全部优先级与边界规则）：
/// - 修复 `"周五截止 终稿校对 !"` / `"截止 10-20 论文"` 无前导空格死线识别；
/// - 修复 `"今晚8点"` / `"明晚8点"` 自动补 PM `+12h`（`20:00` 而非 `08:00`）；
/// - 严格区分 `"法定工作日 / 调休工作日"`（`cn_workday`）与普通 `"工作日"`（`weekly [1,2,3,4,5]`），中文连写无需前导空格；
/// - 支持 `"完成后每N天/周/月/年"`（`mode: .completion`）、`"每月底/每月最后一天"`、`"礼拜X"`、`"15号"`；
/// - 钟点正则带 `(?<!\d)` 防误吞多位数字（如 `"上证3200点"` 绝不误拆为 `00:00`），且预计时长置于钟点解析之后；
/// - 指定周几循环（如周四输入 `"每周一三五"`）自动将起签种子对齐到首个命中周几；
/// - `~搁置` 与日期/循环共存时自动正交归一为 `active`，杜绝联机 400 冲突。
public enum QuickCaptureParser {
    public struct CaptureChip: Equatable, Identifiable, Sendable {
        public enum Kind: String, Equatable, Sendable {
            case date
            case deadline
            case recur
            case list
            case tag
            case priority
            case duration
            case bucket
            case reminder
        }

        public let id: String
        public let kind: Kind
        public let text: String
        public let fruitKind: FruitKind?

        public init(kind: Kind, text: String, fruitKind: FruitKind? = nil) {
            self.id = "\(kind.rawValue):\(text)"
            self.kind = kind
            self.text = text
            self.fruitKind = fruitKind
        }
    }

    public struct ParsedCapture: Equatable, Sendable {
        public var title: String
        public var listId: Int?
        public var listName: String?
        public var fruitKind: FruitKind?
        public var tagNames: [String]
        public var matchedTagIds: [Int]
        public var newTagNames: [String]
        public var planISO: String?
        public var dueISO: String?
        public var reminderISO: String?
        public var remindOffsetMin: Int?
        public var explicitDateYMD: String?
        public var recur: RecurRule?
        public var priority: Int
        public var durationMin: Int?
        public var bucket: TaskBucket
        public var chips: [CaptureChip]
    }

    private static let weekMap: [Character: Int] = [
        "日": 0, "天": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6
    ]

    public static func parse(
        raw: String,
        lists: [TaskList],
        tags: [TaskTag],
        in tz: TimeZone,
        now: Date = Date(),
        contextDayYMD: String? = nil
    ) -> ParsedCapture {
        var work = " \(raw) "
        var chips: [CaptureChip] = []

        // 1. ~待定 / @待定（兼容 ~搁置 / @搁置 / ~暂缓 / @暂缓 / @以后再做）
        var bucket: TaskBucket = .active
        work = replaceRegex(in: work, pattern: #"(?:^|\s)(?:~|@)(?:待定|暂缓|搁置|以后再做)(?=\s|$)"#) { _ in
            bucket = .someday
            return " "
        }

        // 2. @清单（柠檬仅作智能逾期视图，不支持手动绑定为静态所属清单；支持 @收集箱 / @未分类 显式置空清单）
        var listId: Int?
        var listName: String?
        var matchedFruit: FruitKind?
        var explicitInbox = false
        work = replaceRegex(in: work, pattern: #"@([^\s#@!！]+)"#) { groups in
            let token = groups[1]
            if token == "收集箱" || token == "未分类" || token.lowercased() == "inbox" {
                explicitInbox = true
                listId = nil
                listName = "收集箱"
                matchedFruit = nil
                chips.append(CaptureChip(kind: .list, text: "收集箱", fruitKind: nil))
                return " "
            }
            let hit = lists.first { item in
                guard item.kind != .lemon else { return false }
                return item.name == token ||
                    item.shortName == token ||
                    item.name.hasPrefix(token) ||
                    item.kind.fruit?.label == token ||
                    item.kind.fruit?.roleTag == token ||
                    (token == "项目" && item.kind == .tanghulu) ||
                    ((token == "循环" || token == "习惯") && item.kind == .tennis) ||
                    (token == "日常" && item.kind == .bread)
            }
            if let found = hit {
                listId = found.id
                listName = found.shortName
                matchedFruit = found.kind.fruit
                chips.append(CaptureChip(kind: .list, text: found.shortName, fruitKind: found.kind.fruit))
                return " "
            }
            return groups[0]
        }

        // 3. #标签
        var tagNames: [String] = []
        var matchedTagIds: [Int] = []
        var newTagNames: [String] = []
        work = replaceRegex(in: work, pattern: #"#([^\s#@!！]+)"#) { groups in
            let name = String(groups[1].prefix(20))
            if !name.isEmpty && !tagNames.contains(name) && tagNames.count < 10 {
                tagNames.append(name)
                if let existing = tags.first(where: { $0.name == name }) {
                    matchedTagIds.append(existing.id)
                } else {
                    newTagNames.append(name)
                }
                chips.append(CaptureChip(kind: .tag, text: "#\(name)"))
            }
            return " "
        }

        // 4. 优先级 !! / !
        var priority = 0
        work = replaceRegex(in: work, pattern: #"(?:^|\s)([!！]{1,2})(?=\s|$)"#) { groups in
            let bang = groups[1]
            priority = bang.count >= 2 ? 2 : 1
            chips.append(CaptureChip(kind: .priority, text: priority == 2 ? "紧急" : "重要"))
            return " "
        }

        // 5. 循环规则（无需强制前导空格，严格区分法定工作日与普通周一至周五工作日）
        var recur: RecurRule?
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"完成后每(\d+)?(天|日|周|月|年)"#) { groups in
                let step = max(1, Int(groups[1]) ?? 1)
                let f: Freq
                switch groups[2] {
                case "周": f = .weekly
                case "月": f = .monthly
                case "年": f = .yearly
                default: f = .daily
                }
                let r = RecurRule(freq: f, interval: step, mode: .completion)
                recur = r
                chips.append(CaptureChip(kind: .recur, text: r.summaryLabel))
                return " "
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(法定工作日|调休工作日)"#) { _ in
                let r = RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday)
                recur = r
                chips.append(CaptureChip(kind: .recur, text: "法定工作日"))
                return " "
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(每天|每日|每个?工作日|工作日)"#) { groups in
                let token = groups[1]
                if token.contains("工作日") {
                    let r = RecurRule(freq: .weekly, interval: 1, byWeekday: [1, 2, 3, 4, 5])
                    recur = r
                    chips.append(CaptureChip(kind: .recur, text: "工作日"))
                } else {
                    let r = RecurRule(freq: .daily, interval: 1)
                    recur = r
                    chips.append(CaptureChip(kind: .recur, text: "每天"))
                }
                return " "
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"每(?:周|星期|礼拜)([一二三四五六日天、，,]+)"#) { groups in
                let chars = groups[1].compactMap { weekMap[$0] }
                if !chars.isEmpty {
                    let sorted = Array(Set(chars)).sorted()
                    let r = RecurRule(freq: .weekly, interval: 1, byWeekday: sorted)
                    recur = r
                    chips.append(CaptureChip(kind: .recur, text: r.summaryLabel))
                    return " "
                }
                return groups[0]
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"每月(最后一天|月末|月底|\d{1,2})(?:号|日)?"#) { groups in
                let token = groups[1]
                if token == "最后一天" || token == "月末" || token == "月底" {
                    recur = RecurRule(freq: .monthly, interval: 1, byMonthday: [-1])
                } else if let d = Int(token), (1...31).contains(d) {
                    recur = RecurRule(freq: .monthly, interval: 1, byMonthday: [d])
                }
                if let r = recur {
                    chips.append(CaptureChip(kind: .recur, text: r.summaryLabel))
                    return " "
                }
                return groups[0]
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"每隔?(\d+)(天|周|月|年)"#) { groups in
                if let n = Int(groups[1]), (1...99).contains(n) {
                    let f: Freq
                    switch groups[2] {
                    case "周": f = .weekly
                    case "月": f = .monthly
                    case "年": f = .yearly
                    default: f = .daily
                    }
                    let r = RecurRule(freq: f, interval: n)
                    recur = r
                    chips.append(CaptureChip(kind: .recur, text: r.summaryLabel))
                    return " "
                }
                return groups[0]
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(每周|每月|每年)"#) { groups in
                switch groups[1] {
                case "每周": recur = RecurRule(freq: .weekly, interval: 1)
                case "每月": recur = RecurRule(freq: .monthly, interval: 1)
                default: recur = RecurRule(freq: .yearly, interval: 1)
                }
                chips.append(CaptureChip(kind: .recur, text: groups[1]))
                return " "
            }
        }

        if recur != nil && !explicitInbox, let tennis = lists.first(where: { $0.kind == .tennis }) {
            // 正交化规则：一切带周期重复的习惯统一归入「网球」（若未指定或原选了单次「面包」，自动归入网球）
            if listId == nil || matchedFruit == .bread {
                listId = tennis.id
                listName = tennis.shortName
                matchedFruit = .tennis
                chips.removeAll { $0.kind == .list }
                chips.append(CaptureChip(kind: .list, text: tennis.shortName, fruitKind: .tennis))
            }
        }

        // 6. 截止/死线标记（无需前导空格，精准支持 `"周五截止 终稿"` 与 `"截止 10-20 论文"`）
        var isDeadline = false
        work = replaceRegex(in: work, pattern: #"(?:截止|死线)\s*"#) { _ in
            isDeadline = true
            return " "
        }

        // 7. 日期与时段解析
        let todayYMD = TimeZoneHelper.todayKey(now: now, in: tz)
        let nowParts = TimeZoneHelper.wallParts(of: now, in: tz)
        var targetYMD: String?
        var targetHour: Int?
        var targetMinute: Int?
        var dateChipLabel: String?
        var eveningComboDetected = false

        let comboTokens: [(String, Int, Int, String, Bool)] = [
            ("今晚", 0, 20, "今晚", true),
            ("今早", 0, 9, "今早", false),
            ("今晨", 0, 8, "今晨", false),
            ("明早", 1, 9, "明早", false),
            ("明晨", 1, 8, "明晨", false),
            ("明晚", 1, 20, "明晚", true)
        ]
        for (kw, dayOff, hr, label, isEve) in comboTokens where targetYMD == nil {
            if work.contains(kw) {
                targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: dayOff)
                targetHour = hr
                targetMinute = 0
                dateChipLabel = label
                eveningComboDetected = isEve
                work = work.replacingOccurrences(of: kw, with: " ")
            }
        }

        if targetYMD == nil {
            let relDays: [(String, Int)] = [("大后天", 3), ("后天", 2), ("明天", 1), ("明日", 1), ("今天", 0), ("今日", 0)]
            for (kw, off) in relDays {
                if work.contains(kw) {
                    targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: off)
                    dateChipLabel = kw
                    work = work.replacingOccurrences(of: kw, with: " ")
                    break
                }
            }
        }

        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(?<!\d)(\d{1,3})\s*(天|周)后"#) { groups in
                if let n = Int(groups[1]) {
                    let mult = groups[2] == "周" ? 7 : 1
                    targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: n * mult)
                    dateChipLabel = "\(n)\(groups[2])后"
                    return " "
                }
                return groups[0]
            }
        }

        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(下周|本周|这周|周|星期|礼拜)([一二三四五六日天])"#) { groups in
                guard let ch = groups[2].first, let targetDow = weekMap[ch] else { return groups[0] }
                let curDow = TimeZoneHelper.weekday0Sun(forYMD: todayYMD)
                if groups[1] == "下周" {
                    let mondayOffset = 7 - ((curDow + 6) % 7)
                    let dowOffset = (targetDow + 6) % 7
                    targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: mondayOffset + dowOffset)
                    dateChipLabel = "下周\(ch)"
                } else {
                    let delta = (targetDow - curDow + 7) % 7
                    targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: delta)
                    dateChipLabel = "周\(ch)"
                }
                return " "
            }
        }

        // YYYY-MM-DD
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(?<!\d)(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#) { groups in
                if let y = Int(groups[1]), let m = Int(groups[2]), let d = Int(groups[3]) {
                    let candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    if TimeZoneHelper.parseYMD(candidate) != nil {
                        targetYMD = candidate
                        dateChipLabel = String(format: "%02d-%02d", m, d)
                        return " "
                    }
                }
                return groups[0]
            }
        }

        // MM-DD（如 `截止 10-20 论文`）
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)(\d{1,2})-(\d{1,2})(?=\s|$)"#) { groups in
                if let m = Int(groups[1]), let d = Int(groups[2]) {
                    var y = nowParts.year
                    var candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    if candidate < todayYMD {
                        y += 1
                        candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    }
                    if TimeZoneHelper.parseYMD(candidate) != nil {
                        targetYMD = candidate
                        dateChipLabel = String(format: "%02d-%02d", m, d)
                        return " "
                    }
                }
                return groups[0]
            }
        }

        // M月D日
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(?<!\d)(\d{1,2})月(\d{1,2})[日号]?"#) { groups in
                if let m = Int(groups[1]), let d = Int(groups[2]) {
                    var y = nowParts.year
                    var candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    if candidate < todayYMD {
                        y += 1
                        candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    }
                    if TimeZoneHelper.parseYMD(candidate) != nil {
                        targetYMD = candidate
                        dateChipLabel = "\(m)月\(d)日"
                        return " "
                    }
                }
                return groups[0]
            }
        }

        // 单写 D号（如 `25号交房租`）
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)(\d{1,2})号"#) { groups in
                if let d = Int(groups[1]), (1...31).contains(d) {
                    var y = nowParts.year
                    var m = nowParts.month
                    var candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    if TimeZoneHelper.parseYMD(candidate) == nil || candidate < todayYMD {
                        m += 1
                        if m > 12 { m = 1; y += 1 }
                        candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    }
                    if TimeZoneHelper.parseYMD(candidate) != nil {
                        targetYMD = candidate
                        dateChipLabel = "\(m)月\(d)日"
                        return " "
                    }
                }
                return groups[0]
            }
        }

        // 8. 具体钟点（带 `(?<!\d)` 绝不吞噬 `"3200点"`，并修正 `"今晚8点"` / `"明晚8点"` 为 20:00）
        work = replaceRegex(
            in: work,
            pattern: #"(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*(?<!\d)(\d{1,2})(?::(\d{2})(?!\d)|点(?:\s*(\d{1,2})分?|(半))?)"#
        ) { groups in
            guard var hr = Int(groups[2]) else { return groups[0] }
            let meridiem = groups[1]
            var mi = 0
            if !groups[3].isEmpty, let parsedM = Int(groups[3]) {
                mi = parsedM
            } else if !groups[4].isEmpty, let parsedM = Int(groups[4]) {
                mi = parsedM
            } else if groups[5] == "半" {
                mi = 30
            }

            if ["下午", "傍晚", "晚上"].contains(meridiem) && hr < 12 {
                hr += 12
            } else if meridiem == "中午" && hr < 11 {
                hr += 12
            } else if meridiem == "凌晨" && hr == 12 {
                hr = 0
            } else if meridiem.isEmpty && eveningComboDetected && hr >= 1 && hr < 12 {
                hr += 12
            }

            guard (0...23).contains(hr), (0...59).contains(mi) else { return groups[0] }
            targetHour = hr
            targetMinute = mi
            if targetYMD == nil {
                let fallbackYMD = contextDayYMD ?? todayYMD
                targetYMD = fallbackYMD
                dateChipLabel = (fallbackYMD == todayYMD) ? "今天" : String(fallbackYMD.suffix(5))
            }
            return " "
        }

        // 纯时段词（未带具体几点）
        if targetHour == nil {
            let periods: [(String, Int)] = [("早上", 9), ("上午", 9), ("中午", 12), ("下午", 15), ("傍晚", 18), ("晚上", 20)]
            for (kw, hr) in periods {
                if work.contains(kw) {
                    targetHour = hr
                    targetMinute = 0
                    if targetYMD == nil {
                        let fallbackYMD = contextDayYMD ?? todayYMD
                        targetYMD = fallbackYMD
                        dateChipLabel = (fallbackYMD == todayYMD) ? kw : "\(fallbackYMD.suffix(5)) \(kw)"
                    }
                    work = work.replacingOccurrences(of: kw, with: " ")
                    break
                }
            }
        }

        let explicitDateYMD: String? = {
            if let ymd = targetYMD {
                // 若存在明确日期或虽仅有钟点但锚定出了具体日，可供后续分句继承
                return ymd
            }
            return nil
        }()

        // 8b. 自然语言准点/提前预警提醒解析（严格放在预计时长之前，避免 `"提前15分钟提醒"` 的 15分钟被误吞为耗时）
        var relativeReminderDate: Date?
        var advanceRemindOffsetMin: Int?
        var punctualRemindRequested = false

        // (i) 相对当前时刻提醒：如 `"15分钟后提醒我喝水"` / `"半小时后提醒拔电源"` / `"1小时后提醒开会"`
        work = replaceRegex(
            in: work,
            pattern: #"(?:(?<!\d)(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|分|min|m)|(半)\s*小时)\s*(?:后|之后|以后)\s*提醒(?:我|一下)?"#
        ) { groups in
            let mins: Int
            if groups[3] == "半" {
                mins = 30
            } else if let val = Double(groups[1]) {
                let u = groups[2].lowercased()
                mins = (u == "小时" || u == "h" || u == "hr") ? Int((val * 60).rounded()) : Int(val.rounded())
            } else {
                return groups[0]
            }
            guard (1...1440).contains(mins) else { return groups[0] }
            relativeReminderDate = now.addingTimeInterval(Double(mins * 60))
            return " "
        }

        // (ii) 提前 N 分钟/小时预警：如 `"提前15分钟提醒"` / `"提前半小时提醒"` / `"提前1小时提醒"`
        work = replaceRegex(
            in: work,
            pattern: #"提前\s*(?:(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|分|min|m)|(半)\s*小时)\s*提醒(?:我|一下)?"#
        ) { groups in
            let mins: Int
            if groups[3] == "半" {
                mins = 30
            } else if let val = Double(groups[1]) {
                let u = groups[2].lowercased()
                mins = (u == "小时" || u == "h" || u == "hr") ? Int((val * 60).rounded()) : Int(val.rounded())
            } else {
                return groups[0]
            }
            guard (0...1440).contains(mins) else { return groups[0] }
            advanceRemindOffsetMin = mins
            return " "
        }

        // (iii) 准点提醒词：如 `"准点提醒"` / `"准时提醒"` / `"到点提醒"` / `"提醒我"`
        work = replaceRegex(
            in: work,
            pattern: #"(?:准点|准时|到点|按时)\s*提醒(?:我|一下)?|提醒我(?:一下)?"#
        ) { _ in
            punctualRemindRequested = true
            return " "
        }

        // 9. 预计时长（严格放在钟点与提醒解析之后，防误吞 `"9点 30分"` 与 `"提前15分钟提醒"`）
        var durationMin: Int?
        work = replaceRegex(in: work, pattern: #"(?:^|\s)(?<!\d)(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|min|m)(?=\s|$)"#) { groups in
            if let val = Double(groups[1]) {
                let unit = groups[2].lowercased()
                let mins: Int
                if unit == "小时" || unit == "h" || unit == "hr" {
                    mins = Int((val * 60).rounded())
                } else {
                    mins = Int(val.rounded())
                }
                if (5...720).contains(mins) {
                    durationMin = mins
                    chips.append(CaptureChip(kind: .duration, text: mins >= 60 && mins % 60 == 0 ? "\(mins / 60)h" : "\(mins)m"))
                    return " "
                }
            }
            return groups[0]
        }

        // 10. 循环起签种子对齐（指定周几时自动前推到最近命中日）
        if let r = recur {
            let baseDay = targetYMD ?? todayYMD
            if r.freq == .weekly, let wanted = r.byWeekday, !wanted.isEmpty {
                let aligned = alignToByWeekday(fromYMD: baseDay, wanted: wanted)
                if targetYMD == nil {
                    dateChipLabel = (aligned == todayYMD) ? "今天起" : String(aligned.suffix(5))
                }
                targetYMD = aligned
            } else if targetYMD == nil {
                targetYMD = todayYMD
                dateChipLabel = "今天起"
            }
        }

        // 11. `~搁置` 与日期/循环正交归一：有明确排期或循环时自动回归 active，防服务端 400
        if bucket == .someday {
            if recur != nil || targetYMD != nil {
                bucket = .active
            } else {
                chips.append(CaptureChip(kind: .bucket, text: "待定"))
            }
        }

        var planISO: String?
        var dueISO: String?
        var reminderISO: String?
        var remindOffsetMin: Int?
        var anchorDateForReminder: Date?

        if let relDt = relativeReminderDate, targetYMD == nil {
            let relISO = TimeZoneHelper.formatISO(relDt)
            planISO = relISO
            reminderISO = relISO
            remindOffsetMin = 0
            let wp = TimeZoneHelper.wallParts(of: relDt, in: tz)
            chips.insert(CaptureChip(kind: .date, text: String(format: "今天 %02d:%02d", wp.hour, wp.minute)), at: 0)
            chips.append(CaptureChip(kind: .reminder, text: String(format: "提醒 %02d:%02d", wp.hour, wp.minute)))
        } else if let ymdStr = targetYMD, let (y, m, d) = TimeZoneHelper.parseYMD(ymdStr) {
            let hh = targetHour ?? 9
            let mm = targetMinute ?? 0
            let dt = TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, second: 0, in: tz)
            anchorDateForReminder = dt
            let iso = TimeZoneHelper.formatISO(dt)
            let timeSuffix = targetHour != nil ? String(format: " %02d:%02d", hh, mm) : ""
            let chipText = (isDeadline ? "截止 " : "") + (dateChipLabel ?? ymdStr) + timeSuffix

            if isDeadline || recur != nil {
                dueISO = iso
                if var r = recur {
                    r = RecurrenceEngine.withAnchor(r, dueISO: iso)
                    recur = r
                }
                chips.insert(CaptureChip(kind: isDeadline ? .deadline : .date, text: chipText), at: 0)
            } else {
                planISO = iso
                chips.insert(CaptureChip(kind: .date, text: chipText), at: 0)
            }
        }

        if reminderISO == nil {
            if let relDt = relativeReminderDate {
                reminderISO = TimeZoneHelper.formatISO(relDt)
                remindOffsetMin = 0
                let wp = TimeZoneHelper.wallParts(of: relDt, in: tz)
                chips.append(CaptureChip(kind: .reminder, text: String(format: "提醒 %02d:%02d", wp.hour, wp.minute)))
            } else if let offset = advanceRemindOffsetMin, let anchor = anchorDateForReminder {
                let rDt = anchor.addingTimeInterval(Double(-offset * 60))
                reminderISO = TimeZoneHelper.formatISO(rDt)
                remindOffsetMin = offset
                let wp = TimeZoneHelper.wallParts(of: rDt, in: tz)
                chips.append(CaptureChip(kind: .reminder, text: String(format: "提醒 %02d:%02d", wp.hour, wp.minute)))
            } else if punctualRemindRequested, let anchor = anchorDateForReminder {
                reminderISO = TimeZoneHelper.formatISO(anchor)
                remindOffsetMin = 0
                let wp = TimeZoneHelper.wallParts(of: anchor, in: tz)
                chips.append(CaptureChip(kind: .reminder, text: String(format: "提醒 %02d:%02d", wp.hour, wp.minute)))
            }
        }

        let cleanedTitle = work
            .replacingOccurrences(of: #"(?<=[\u4e00-\u9fa5])\s+(?=[\u4e00-\u9fa5])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ParsedCapture(
            title: cleanedTitle.isEmpty ? raw.trimmingCharacters(in: .whitespacesAndNewlines) : cleanedTitle,
            listId: listId,
            listName: listName,
            fruitKind: matchedFruit,
            tagNames: tagNames,
            matchedTagIds: matchedTagIds,
            newTagNames: newTagNames,
            planISO: planISO,
            dueISO: dueISO,
            reminderISO: reminderISO,
            remindOffsetMin: remindOffsetMin,
            explicitDateYMD: explicitDateYMD,
            recur: recur,
            priority: priority,
            durationMin: durationMin,
            bucket: bucket,
            chips: chips
        )
    }

    private static func alignToByWeekday(fromYMD: String, wanted: [Int]) -> String {
        let set = Set(wanted)
        for offset in 0..<7 {
            let candidate = TimeZoneHelper.shiftYMD(fromYMD, days: offset)
            if set.contains(TimeZoneHelper.weekday0Sun(forYMD: candidate)) {
                return candidate
            }
        }
        return fromYMD
    }

    private static func replaceRegex(
        in source: String,
        pattern: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let ns = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return source }
        var result = source
        for match in matches.reversed() {
            var groups: [String] = []
            for idx in 0..<match.numberOfRanges {
                let r = match.range(at: idx)
                if r.location != NSNotFound {
                    groups.append((result as NSString).substring(with: r))
                } else {
                    groups.append("")
                }
            }
            let replacement = transform(groups)
            if let swiftRange = Range(match.range, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }
}
