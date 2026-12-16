import Foundation

/// 一句话自然语言快速添加解析器（1:1 对齐 `shared/capture.ts`）。
/// 支持日期（今天/明天/后天/明早/今晚/下周三/周五/3天后/10月3日/截止X）、时间（9点/14:30/下午3点半）、
/// 循环（每天/工作日/每周一三五/每月15号/每年）、优先级（! / !!）、果篮（@糖葫芦/@网球/@面包/@柠檬）、标签（#标签）、时长（45分钟/1.5h）及搁置（~搁置）。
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
        now: Date = Date()
    ) -> ParsedCapture {
        var work = " \(raw) "
        var chips: [CaptureChip] = []

        // 1. ~搁置 / @搁置
        var bucket: TaskBucket = .active
        work = replaceRegex(in: work, pattern: #"(?:^|\s)(?:~搁置|@搁置)(?=\s|$)"#) { _ in
            bucket = .someday
            chips.append(CaptureChip(kind: .bucket, text: "搁置"))
            return " "
        }

        // 2. @清单（匹配全名、短名或四果别名）
        var listId: Int?
        var listName: String?
        var matchedFruit: FruitKind?
        work = replaceRegex(in: work, pattern: #"@([^\s#@!！]+)"#) { groups in
            let token = groups[1]
            let hit = lists.first { item in
                item.name == token ||
                item.shortName == token ||
                item.name.hasPrefix(token) ||
                (token == "项目" && item.kind == .tanghulu) ||
                (token == "循环" && item.kind == .tennis) ||
                (token == "日常" && item.kind == .bread) ||
                (token == "逾期" && item.kind == .lemon)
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
            let name = groups[1]
            if !tagNames.contains(name) {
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

        // 4. 优先级 !! / ！! / !
        var priority = 0
        work = replaceRegex(in: work, pattern: #"(?:^|\s)([!！]{1,2})(?=\s|$)"#) { groups in
            let bang = groups[1]
            priority = bang.count >= 2 ? 2 : 1
            chips.append(CaptureChip(kind: .priority, text: priority == 2 ? "急" : "要紧"))
            return " "
        }

        // 5. 预计时长：45分钟 / 30m / 1.5小时 / 2h
        var durationMin: Int?
        work = replaceRegex(in: work, pattern: #"(?:^|\s)(\d+(?:\.\d+)?)\s*(小时|h|hr|分钟|分|min|m)(?=\s|$)"#) { groups in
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

        // 6. 循环规则
        var recur: RecurRule?
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)(每天|每日|工作日|法定工作日)"#) { groups in
                let token = groups[1]
                if token.contains("工作日") {
                    recur = RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday)
                    chips.append(CaptureChip(kind: .recur, text: "工作日"))
                } else {
                    recur = RecurRule(freq: .daily, interval: 1)
                    chips.append(CaptureChip(kind: .recur, text: "每天"))
                }
                return " "
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)每周([一二三四五六日天、，,]+)"#) { groups in
                let chars = groups[1].compactMap { weekMap[$0] }
                if !chars.isEmpty {
                    let sorted = Array(Set(chars)).sorted()
                    recur = RecurRule(freq: .weekly, interval: 1, byWeekday: sorted)
                    chips.append(CaptureChip(kind: .recur, text: recur!.summaryLabel))
                    return " "
                }
                return groups[0]
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)每月(\d{1,2}|月末)(?:号|日)?"#) { groups in
                let token = groups[1]
                if token == "月末" {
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
            work = replaceRegex(in: work, pattern: #"(?:^|\s)(每周|每月|每年)"#) { groups in
                switch groups[1] {
                case "每周": recur = RecurRule(freq: .weekly, interval: 1)
                case "每月": recur = RecurRule(freq: .monthly, interval: 1)
                default: recur = RecurRule(freq: .yearly, interval: 1)
                }
                chips.append(CaptureChip(kind: .recur, text: groups[1]))
                return " "
            }
        }
        if recur == nil {
            work = replaceRegex(in: work, pattern: #"(?:^|\s)每隔?(\d+)(天|周|月)"#) { groups in
                if let n = Int(groups[1]), n >= 1 {
                    let f: Freq = groups[2] == "天" ? .daily : (groups[2] == "周" ? .weekly : .monthly)
                    recur = RecurRule(freq: f, interval: n)
                    chips.append(CaptureChip(kind: .recur, text: recur!.summaryLabel))
                    return " "
                }
                return groups[0]
            }
        }

        // 若包含循环但未显式指定果篮，自动归入「网球 · 循环」（可被用户手动覆盖）
        if recur != nil && listId == nil, let tennis = lists.first(where: { $0.kind == .tennis }) {
            listId = tennis.id
            listName = tennis.shortName
            matchedFruit = .tennis
            chips.append(CaptureChip(kind: .list, text: tennis.shortName, fruitKind: .tennis))
        }

        // 7. 截止标记检测（「截止 / 死线」）
        var isDeadline = false
        work = replaceRegex(in: work, pattern: #"(?:^|\s)(?:截止|死线)\s*"#) { _ in
            isDeadline = true
            return " "
        }

        // 8. 日期与时段解析
        let todayYMD = TimeZoneHelper.todayKey(now: now, in: tz)
        var targetYMD: String?
        var targetHour: Int?
        var targetMinute: Int?
        var dateChipLabel: String?

        // 组合词：今晚 / 明早 / 明晨 / 明晚
        let comboTokens: [(String, Int, Int, String)] = [
            ("今晚", 0, 20, "今晚"),
            ("今早", 0, 9, "今早"),
            ("明早", 1, 9, "明早"),
            ("明晨", 1, 8, "明晨"),
            ("明晚", 1, 20, "明晚")
        ]
        for (kw, dayOff, hr, label) in comboTokens where targetYMD == nil {
            if work.contains(kw) {
                targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: dayOff)
                targetHour = hr
                targetMinute = 0
                dateChipLabel = label
                work = work.replacingOccurrences(of: kw, with: " ")
            }
        }

        // 今天 / 明天 / 后天 / 大后天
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

        // N天后 / N周后
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(\d+)\s*(天|周)后"#) { groups in
                if let n = Int(groups[1]) {
                    let mult = groups[2] == "周" ? 7 : 1
                    targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: n * mult)
                    dateChipLabel = "\(n)\(groups[2])后"
                    return " "
                }
                return groups[0]
            }
        }

        // 下周X / 本周X / 周X
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(下周|本周|这周|周|星期)([一二三四五六日天])"#) { groups in
                guard let ch = groups[2].first, let targetDow = weekMap[ch] else { return groups[0] }
                let curDow = TimeZoneHelper.weekday0Sun(forYMD: todayYMD)
                if groups[1] == "下周" {
                    let toNextMon = ((1 - curDow + 7) % 7) == 0 ? 7 : ((1 - curDow + 7) % 7) + (curDow == 1 ? 7 : 0)
                    let mondayOffset = 7 - ((curDow + 6) % 7)
                    let dowOffset = (targetDow + 6) % 7
                    let _ = toNextMon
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

        // YYYY-MM-DD 或 M月D日
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(\d{4})-(\d{1,2})-(\d{1,2})"#) { groups in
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
        if targetYMD == nil {
            work = replaceRegex(in: work, pattern: #"(\d{1,2})月(\d{1,2})[日号]?"#) { groups in
                let parts = TimeZoneHelper.wallParts(of: now, in: tz)
                if let m = Int(groups[1]), let d = Int(groups[2]) {
                    var y = parts.year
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

        // 9. 具体钟点：下午3点半 / 14:30 / 9点
        work = replaceRegex(in: work, pattern: #"(凌晨|早上|上午|中午|下午|傍晚|晚上)?\s*(\d{1,2})(?::(\d{2})|点(?:(\d{1,2})分?|(半))?)"#) { groups in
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
            }
            guard (0...23).contains(hr), (0...59).contains(mi) else { return groups[0] }
            targetHour = hr
            targetMinute = mi
            if targetYMD == nil {
                targetYMD = todayYMD
                dateChipLabel = "今天"
            }
            return " "
        }

        // 纯时段词（早上/下午/晚上）未带具体几点
        if targetHour == nil {
            let periods: [(String, Int)] = [("早上", 9), ("上午", 9), ("中午", 12), ("下午", 15), ("傍晚", 18), ("晚上", 20)]
            for (kw, hr) in periods {
                if work.contains(kw) {
                    targetHour = hr
                    targetMinute = 0
                    if targetYMD == nil {
                        targetYMD = todayYMD
                        dateChipLabel = kw
                    }
                    work = work.replacingOccurrences(of: kw, with: " ")
                    break
                }
            }
        }

        // 循环任务必须有起签种子 due_at（与服务端一致）
        if recur != nil && targetYMD == nil {
            targetYMD = todayYMD
            dateChipLabel = "今天起"
        }

        var planISO: String?
        var dueISO: String?
        if let ymdStr = targetYMD, let (y, m, d) = TimeZoneHelper.parseYMD(ymdStr) {
            let hh = targetHour ?? 9
            let mm = targetMinute ?? 0
            let dt = TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, second: 0, in: tz)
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

        let cleanedTitle = work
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
            recur: recur,
            priority: priority,
            durationMin: durationMin,
            bucket: bucket,
            chips: chips
        )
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
