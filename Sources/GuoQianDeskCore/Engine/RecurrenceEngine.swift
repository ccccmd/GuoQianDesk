import Foundation

/// 纯函数循环推进与日历虚拟实例展开引擎（1:1 移植 `server/src/recurrence.ts`）。
/// 支持锚点月末夹逼恢复（每月 31 号 -> 2/28 -> 3/31）、完成后推算模式（`completion`）及中国法定工作日/节假日跳过与顺延。
public enum RecurrenceEngine {
    public static let maxHolidayShift = 30
    public static let maxExpansionDays = 1600

    public static func withAnchor(_ rule: RecurRule, dueISO: String?, reset: Bool = false) -> RecurRule {
        guard let due = dueISO, !due.isEmpty else { return rule }
        var copy = rule
        if copy.mode == .completion {
            copy.anchor = nil
            return copy
        }
        if copy.anchor == nil || reset {
            copy.anchor = due
        }
        return copy
    }

    public static func nextOccurrence(
        rule: RecurRule,
        seedISO: String,
        in tz: TimeZone,
        completedAtISO: String? = nil
    ) -> String? {
        guard let seedDate = TimeZoneHelper.parseISO(seedISO, defaultTimeZone: tz) else { return nil }
        let baseDate: Date
        if rule.mode == .completion,
           let cISO = completedAtISO,
           let cDate = TimeZoneHelper.parseISO(cISO, defaultTimeZone: tz) {
            baseDate = cDate
        } else {
            baseDate = seedDate
        }
        let afterDay = dayNumber(of: baseDate, in: tz)
        let seq = occurrences(rule: rule, seed: seedDate, after: afterDay, in: tz, window: nil, limit: 1)
        return seq.first.map(TimeZoneHelper.formatISO)
    }

    public static func virtualOccurrences(
        rule: RecurRule,
        seedISO: String,
        fromISO: String,
        toISO: String,
        in tz: TimeZone,
        now: Date = Date()
    ) -> [String] {
        guard let seed = TimeZoneHelper.parseISO(seedISO, defaultTimeZone: tz),
              let from = TimeZoneHelper.parseISO(fromISO, defaultTimeZone: tz),
              let to = TimeZoneHelper.parseISO(toISO, defaultTimeZone: tz),
              from <= to, seed < to else {
            return []
        }
        var after = dayNumber(of: seed, in: tz)
        if rule.mode == .completion {
            after = max(after, dayNumber(of: now, in: tz))
        }
        let first = dayNumber(of: from, in: tz)
        let last = min(dayNumber(of: to, in: tz), first + maxExpansionDays - 1)
        let dates = occurrences(rule: rule, seed: seed, after: after, in: tz, window: (first, last), limit: nil)
        return dates.filter { $0 >= from && $0 <= to }.map(TimeZoneHelper.formatISO)
    }

    /// 计算给定日期窗口 `[fromYMD, toYMD]`（且不早于 `activeSinceYMD`）内按 `RecurRule` 应触发的全部日历日集合（供网球 14 日回球轨迹带与连续完成衰减判定使用，完整支持 `anchor`、`nthWeekday`、月末夹逼、法定节假日顺延与 `until`）。
    public static func scheduledDayKeys(
        rule: RecurRule,
        seedISO: String,
        fromYMD: String,
        toYMD: String,
        activeSinceYMD: String,
        in tz: TimeZone
    ) -> Set<String> {
        guard let seedDate = TimeZoneHelper.parseISO(seedISO, defaultTimeZone: tz),
              let fromDay = TimeZoneHelper.daysFromYMD(fromYMD),
              let toDay = TimeZoneHelper.daysFromYMD(toYMD),
              let sinceDay = TimeZoneHelper.daysFromYMD(activeSinceYMD) else {
            return []
        }
        let effFrom = max(fromDay, sinceDay)
        if effFrom > toDay { return [] }

        if rule.mode == .completion {
            let seedYMD = TimeZoneHelper.wallParts(of: seedDate, in: tz).ymd
            if seedYMD >= TimeZoneHelper.ymdFromDays(effFrom) && seedYMD <= toYMD {
                return [seedYMD]
            }
            return []
        }

        let shift = (rule.calendarPolicy == .skip_cn_holiday && rule.holidayShift == .next_workday)
        let after = effFrom - 1 - (shift ? maxHolidayShift : 0)
        let dates = occurrences(rule: rule, seed: seedDate, after: after, in: tz, window: (effFrom, toDay), limit: nil)
        return Set(dates.map { TimeZoneHelper.wallParts(of: $0, in: tz).ymd })
    }

    // MARK: - 内部整数天日历运算

    private static func dayNumber(of date: Date, in tz: TimeZone) -> Int {
        let w = TimeZoneHelper.wallParts(of: date, in: tz)
        return TimeZoneHelper.daysFromCivil(year: w.year, month: w.month, day: w.day)
    }

    private static func monthIndex(forDay day: Int) -> Int {
        let (y, m, _) = TimeZoneHelper.civilFromDays(day)
        return y * 12 + (m - 1)
    }

    private static func untilDay(until: String?, in tz: TimeZone) -> Int? {
        guard let raw = until?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let prefix10 = String(raw.prefix(10))
        if raw.count == 10 || (!raw.hasSuffix("Z") && !raw.dropFirst(10).contains("+") && !raw.dropFirst(10).contains("-")) {
            if let d = TimeZoneHelper.daysFromYMD(prefix10) {
                return d
            }
        }
        if let dt = TimeZoneHelper.parseISO(raw, defaultTimeZone: tz) {
            return dayNumber(of: dt, in: tz)
        }
        return nil
    }

    private static func monthDays(rule: RecurRule, firstDayOfMonth: Int, monthLength: Int, anchorDayOfMonth: Int) -> [Int] {
        if rule.freq == .monthly {
            if let nw = rule.nthWeekday {
                let dow = nw.weekday
                if nw.nth == -1 {
                    let lastDow = TimeZoneHelper.weekday0Sun(forDays: firstDayOfMonth + monthLength - 1)
                    let diff = (lastDow - dow + 7) % 7
                    return [monthLength - diff]
                } else {
                    let firstDow = TimeZoneHelper.weekday0Sun(forDays: firstDayOfMonth)
                    let day = 1 + (dow - firstDow + 7) % 7 + 7 * (nw.nth - 1)
                    return day <= monthLength ? [day] : []
                }
            }
            if let mds = rule.byMonthday, !mds.isEmpty {
                let clamped = Set(mds.map { $0 == -1 ? monthLength : min(max(1, $0), monthLength) })
                return clamped.sorted()
            }
        }
        return [min(anchorDayOfMonth, monthLength)]
    }

    private static func searchEnd(rule: RecurRule, after: Int) -> Int {
        let calLast = TimeZoneHelper.daysFromCivil(year: CnHolidayCalendar.lastRecordedYear, month: 12, day: 31)
        let start = max(after, calLast)
        let step = max(1, rule.interval)
        let period = (rule.freq == .daily || rule.freq == .weekly) ? 7 : 146097
        let maxCap = TimeZoneHelper.daysFromCivil(year: 9999, month: 12, day: 31)
        return min(start + period * step, maxCap)
    }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int {
        let q = a / b
        let r = a % b
        return (r != 0 && ((r < 0) != (b < 0))) ? (q - 1) : q
    }

    private static func ceilDiv(_ a: Int, _ b: Int) -> Int {
        -floorDiv(-a, b)
    }

    private static func occurrences(
        rule: RecurRule,
        seed: Date,
        after: Int,
        in tz: TimeZone,
        window: (from: Int, to: Int)?,
        limit: Int?
    ) -> [Date] {
        let anchorDate: Date = {
            if rule.mode != .completion,
               let aStr = rule.anchor,
               let parsed = TimeZoneHelper.parseISO(aStr, defaultTimeZone: tz) {
                return parsed
            }
            return seed
        }()
        let base = (rule.mode == .completion) ? after : dayNumber(of: anchorDate, in: tz)
        let shift = (rule.calendarPolicy == .skip_cn_holiday && rule.holidayShift == .next_workday)
        let from = max(after + 1, window.map { $0.from - (shift ? maxHolidayShift : 0) } ?? (after + 1))
        let uDay = untilDay(until: rule.until, in: tz) ?? Int.max
        let to = min(uDay, window?.to ?? searchEnd(rule: rule, after: after))
        if from > to { return [] }

        let anchorParts = TimeZoneHelper.wallParts(of: anchorDate, in: tz)
        var results: [Date] = []
        var last = after

        func acceptCandidate(_ raw: Int) -> Bool {
            if raw <= last { return false }
            var day = raw
            if let policy = rule.calendarPolicy, policy != .all {
                let end = shift ? min(to, raw + maxHolidayShift) : raw
                while day <= end && !CnHolidayCalendar.isWorkday(TimeZoneHelper.ymdFromDays(day)) {
                    day += 1
                }
                if day > end { return false }
            }
            last = day
            if let w = window, day < w.from { return false }
            let (y, m, d) = TimeZoneHelper.civilFromDays(day)
            let dt = TimeZoneHelper.instant(
                year: y, month: m, day: d,
                hour: anchorParts.hour, minute: anchorParts.minute, second: anchorParts.second,
                in: tz
            )
            results.append(dt)
            if let lim = limit, results.count >= lim {
                return true
            }
            return false
        }

        let step = max(1, rule.interval)
        switch rule.freq {
        case .daily:
            let start = base + ceilDiv(from - base, step) * step
            var day = start
            while day <= to {
                if acceptCandidate(day) { return results }
                day += step
            }

        case .weekly:
            let monday = base - ((TimeZoneHelper.weekday0Sun(forDays: base) + 6) % 7)
            let wanted = (rule.byWeekday?.isEmpty == false) ? rule.byWeekday! : [TimeZoneHelper.weekday0Sun(forDays: base)]
            let offsets = Set(wanted.map { ($0 + 6) % 7 }).sorted()
            let weeks = 7 * step
            var week = monday + floorDiv(from - monday, weeks) * weeks
            while week <= to {
                for off in offsets {
                    let day = week + off
                    if day >= from && day <= to {
                        if acceptCandidate(day) { return results }
                    }
                }
                week += weeks
            }

        case .monthly, .yearly:
            let months = (rule.freq == .yearly) ? (step * 12) : step
            let baseMonth = monthIndex(forDay: base)
            let (_, _, anchorDOM) = TimeZoneHelper.civilFromDays(base)
            var month = baseMonth + ceilDiv(monthIndex(forDay: from) - baseMonth, months) * months
            let endMonth = monthIndex(forDay: to)
            while month <= endMonth {
                let y = floorDiv(month, 12)
                let m = (month - y * 12) + 1
                let first = TimeZoneHelper.daysFromCivil(year: y, month: m, day: 1)
                let next = (m == 12)
                    ? TimeZoneHelper.daysFromCivil(year: y + 1, month: 1, day: 1)
                    : TimeZoneHelper.daysFromCivil(year: y, month: m + 1, day: 1)
                for dom in monthDays(rule: rule, firstDayOfMonth: first, monthLength: next - first, anchorDayOfMonth: anchorDOM) {
                    let day = first + dom - 1
                    if day >= from && day <= to {
                        if acceptCandidate(day) { return results }
                    }
                }
                month += months
            }
        }

        return results
    }
}
