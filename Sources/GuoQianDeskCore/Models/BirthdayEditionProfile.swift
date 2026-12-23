import Foundation

/// 果签桌面端 · 生辰特制版专属镌刻档案（`edition/birthday`）。
/// 集中承载寿星昵称、篆印印文、生辰月日、手书卷轴贺词、落款署名与「生辰一日微仪式签」种子定义。
public struct BirthdayEditionProfile: Codable, Equatable, Sendable {
    public struct RitualSeedItem: Codable, Equatable, Sendable {
        public let title: String
        public let notes: String
        public let fruit: FruitKind
        public let hour: Int
        public let minute: Int
        public let subtasks: [String]

        public init(
            title: String,
            notes: String = "",
            fruit: FruitKind,
            hour: Int,
            minute: Int = 0,
            subtasks: [String] = []
        ) {
            self.title = title
            self.notes = notes
            self.fruit = fruit
            self.hour = hour
            self.minute = minute
            self.subtasks = subtasks
        }
    }

    public let recipientName: String
    public let sealText: String
    public var birthdayMonth: Int
    public var birthdayDay: Int
    public let isLunarBirthday: Bool
    public let ageNumber: Int?
    public let coverEyebrow: String
    public let coverTitle: String
    public let coverSubtitle: String
    public let scrollHeadline: String
    public let blessingLines: [String]
    public let senderSignature: String
    public let countdownTitle: String
    public let ritualSeeds: [RitualSeedItem]

    public init(
        recipientName: String,
        sealText: String,
        birthdayMonth: Int,
        birthdayDay: Int,
        isLunarBirthday: Bool = false,
        ageNumber: Int? = nil,
        coverEyebrow: String,
        coverTitle: String,
        coverSubtitle: String,
        scrollHeadline: String,
        blessingLines: [String],
        senderSignature: String,
        countdownTitle: String,
        ritualSeeds: [RitualSeedItem]
    ) {
        let clampedM = min(12, max(1, birthdayMonth))
        let maxD = Self.maxDays(inMonth: clampedM, leapYear: true)
        let clampedD = min(maxD, max(1, birthdayDay))

        self.recipientName = recipientName
        self.sealText = sealText
        self.birthdayMonth = clampedM
        self.birthdayDay = clampedD
        self.isLunarBirthday = isLunarBirthday
        self.ageNumber = ageNumber
        self.coverEyebrow = coverEyebrow
        self.coverTitle = coverTitle
        self.coverSubtitle = coverSubtitle
        self.scrollHeadline = scrollHeadline
        self.blessingLines = blessingLines
        self.senderSignature = senderSignature
        self.countdownTitle = countdownTitle
        self.ritualSeeds = ritualSeeds
    }

    public static let hardcodedBirthdayMonth: Int = 1
    public static let hardcodedBirthdayDay: Int = 1

    /// 通用纪念版占位模板（公开标准版默认不启用，不含任何私人信息）。
    public static let embeddedGift = BirthdayEditionProfile(
        recipientName: "挚友",
        sealText: "岁岁常欢",
        birthdayMonth: hardcodedBirthdayMonth,
        birthdayDay: hardcodedBirthdayDay,
        isLunarBirthday: false,
        ageNumber: nil,
        coverEyebrow: "纪念日特别定制",
        coverTitle: "致 亲爱的朋友",
        coverSubtitle: "拆开这份祝福 · 愿新的一岁闪闪发光",
        scrollHeadline: "祝你生日快乐",
        blessingLines: [
            "愿你岁岁常欢愉，万事皆胜意，",
            "把每一天都过得像糖葫芦般清甜晶亮、",
            "像刚出炉的暖面包一样松软发光。",
            "新的一岁，平安喜乐，顺遂无忧。"
        ],
        senderSignature: "真挚祝福 · 岁岁相伴",
        countdownTitle: "生日纪念",
        ritualSeeds: [
            RitualSeedItem(
                title: "拆开生日贺卡，收下这份生日祝福",
                notes: "生日快乐！随时点顶部「贺卡」都能重新打开生日祝福。",
                fruit: .tanghulu,
                hour: 10,
                minute: 0,
                subtasks: ["吹灭生日蜡烛许个愿", "读完生日祝福信"]
            ),
            RitualSeedItem(
                title: "吃一块喜欢的蛋糕与甜点，把今日份甜蜜吃进心里",
                notes: "今日甜度满分，不计卡路里。",
                fruit: .bread,
                hour: 14,
                minute: 30
            ),
            RitualSeedItem(
                title: "拍一张今日笑脸纪念照，留住生日好时光",
                notes: "记录这一岁闪闪发光的时刻。",
                fruit: .bread,
                hour: 18,
                minute: 30
            ),
            RitualSeedItem(
                title: "闭上眼许一个生日心愿",
                notes: "不必告诉别人，悄悄藏进星光里。",
                fruit: .tanghulu,
                hour: 21,
                minute: 30
            )
        ]
    )

    public func withMonthDay(month: Int, day: Int) -> BirthdayEditionProfile {
        var copy = self
        let m = min(12, max(1, month))
        let d = min(Self.maxDays(inMonth: m, leapYear: true), max(1, day))
        copy.birthdayMonth = m
        copy.birthdayDay = d
        return copy
    }

    public var formattedBirthdayLabel: String {
        if isLunarBirthday {
            return String(format: "农历 %d月%d日", birthdayMonth, birthdayDay)
        }
        return String(format: "%d月%d日", birthdayMonth, birthdayDay)
    }

    /// 判定给定 `YYYY-MM-DD` 是否命中寿星生辰吉日（平年 2 月 28 日兼容 2 月 29 日生辰）。
    public func isBirthday(ymd: String) -> Bool {
        guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return false }
        if isLunarBirthday {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = TimeZone(secondsFromGMT: 0)!
            var comps = DateComponents()
            comps.year = y
            comps.month = m
            comps.day = d
            comps.hour = 12
            guard let date = gregorian.date(from: comps) else { return false }
            var chinese = Calendar(identifier: .chinese)
            chinese.timeZone = TimeZone(secondsFromGMT: 0)!
            let lc = chinese.dateComponents([.month, .day], from: date)
            let isLeap = lc.isLeapMonth ?? false
            return !isLeap && lc.month == birthdayMonth && lc.day == birthdayDay
        }

        if birthdayMonth == 2 && birthdayDay == 29 && !Self.isLeapYear(y) {
            return m == 2 && d == 28
        }
        return m == birthdayMonth && d == birthdayDay
    }

    /// 生成供 `CountdownItem`（`recurrence: .yearly`）锚定的当年基准 `YYYY-MM-DD`。
    public func anchorTargetYMD(referenceTodayYMD: String) -> String {
        let refYear = TimeZoneHelper.parseYMD(referenceTodayYMD)?.0 ?? 2026
        if birthdayMonth == 2 && birthdayDay == 29 && !Self.isLeapYear(refYear) {
            // 锚定闰年 2024-02-29，使 CountdownItem.resolvedTargetYMD 在后续闰年精准落回 02-29 而不退化为 02-28
            return "2024-02-29"
        }
        let maxD = Self.maxDays(inMonth: birthdayMonth, leapYear: Self.isLeapYear(refYear))
        let safeDay = min(maxD, birthdayDay)
        return String(format: "%04d-%02d-%02d", refYear, birthdayMonth, safeDay)
    }

    /// 计算距离下一个生辰吉日的天数（`0` 表示生辰就在今天）。
    public func daysUntilNextBirthday(from todayYMD: String) -> Int {
        if isBirthday(ymd: todayYMD) { return 0 }
        let probe = CountdownItem(
            id: 0,
            title: countdownTitle,
            target_ymd: anchorTargetYMD(referenceTodayYMD: todayYMD),
            recurrence: .yearly,
            fruit_kind: .tanghulu,
            is_pinned: true
        )
        return max(0, probe.daysDelta(from: todayYMD))
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    public static func maxDays(inMonth month: Int, leapYear: Bool) -> Int {
        switch month {
        case 2: return leapYear ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }
}
