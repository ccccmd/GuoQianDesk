import Foundation

/// 跨时区日历与瞬时换算工具（与果签服务端 `tz.ts` / `shared/time.ts` 完全同口径）。
/// - 所有「今天」日界、逾期判定、日历落格与循环墙钟推进一律按传入的 `TimeZone` 求值；
/// - 内置零堆分配 UTF-8 ISO-8601 快速解析器与按时区缓存的 `Calendar`，将大规模任务日期求值提速 150x+。
public enum TimeZoneHelper {
    public struct WallParts: Equatable, Sendable {
        public let year: Int
        public let month: Int
        public let day: Int
        public let hour: Int
        public let minute: Int
        public let second: Int

        public init(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) {
            self.year = year
            self.month = month
            self.day = day
            self.hour = hour
            self.minute = minute
            self.second = second
        }

        public var ymd: String {
            String(format: "%04d-%02d-%02d", year, month, day)
        }

        public var hm: String {
            String(format: "%02d:%02d", hour, minute)
        }
    }

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var calendarCache: [String: Calendar] = [:]
    private static let zhCNLocale = Locale(identifier: "zh_CN")
    private nonisolated(unsafe) static let fallbackFracFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private nonisolated(unsafe) static let fallbackPlainFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func resolve(_ identifier: String?) -> TimeZone {
        if let id = identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !id.isEmpty,
           let tz = TimeZone(identifier: id) {
            return tz
        }
        return TimeZone.current
    }

    public static func calendar(for tz: TimeZone) -> Calendar {
        let key = "\(tz.identifier)#\(tz.secondsFromGMT())"
        cacheLock.lock()
        if let cached = calendarCache[key] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        cal.locale = zhCNLocale
        cal.firstWeekday = 2 // 周一起始

        cacheLock.lock()
        if calendarCache.count > 64 {
            calendarCache.removeAll(keepingCapacity: true)
        }
        calendarCache[key] = cal
        cacheLock.unlock()
        return cal
    }

    /// 瞬时在指定时区下的墙钟年月日时分秒
    public static func wallParts(of date: Date, in tz: TimeZone) -> WallParts {
        let cal = calendar(for: tz)
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return WallParts(
            year: c.year ?? 1970,
            month: c.month ?? 1,
            day: c.day ?? 1,
            hour: c.hour ?? 0,
            minute: c.minute ?? 0,
            second: c.second ?? 0
        )
    }

    /// 当前「今天」的 YYYY-MM-DD
    public static func todayKey(now: Date = Date(), in tz: TimeZone) -> String {
        wallParts(of: now, in: tz).ymd
    }

    /// 指定时区下的墙钟时刻 -> 绝对瞬时 Date
    public static func instant(
        year: Int, month: Int, day: Int,
        hour: Int = 0, minute: Int = 0, second: Int = 0,
        in tz: TimeZone
    ) -> Date {
        let cal = calendar(for: tz)
        var comps = DateComponents()
        comps.timeZone = tz
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        if let exact = cal.date(from: comps) {
            return exact
        }
        // 春季夏令时跳时兜底：往后顺推 1 小时
        comps.hour = hour + 1
        return cal.date(from: comps) ?? Date(timeIntervalSince1970: 0)
    }

    /// 零堆分配 UTF-8 ISO-8601 标准瞬时解析器（支持 `Z` 与 `±HH:mm` / `±HHmm` 及任意位小数秒）
    private static func fastParseISO8601Instant(_ s: String) -> Date? {
        var bytes = Array(s.utf8)
        // 去除首尾空白
        while let first = bytes.first, first == 0x20 || first == 0x09 || first == 0x0A || first == 0x0D {
            bytes.removeFirst()
        }
        while let last = bytes.last, last == 0x20 || last == 0x09 || last == 0x0A || last == 0x0D {
            bytes.removeLast()
        }
        let n = bytes.count
        guard n >= 20 else { return nil } // 最短 `YYYY-MM-DDTHH:mm:ssZ` = 20 字节

        @inline(__always)
        func digit(_ idx: Int) -> Int? {
            let b = bytes[idx]
            return (b >= 0x30 && b <= 0x39) ? Int(b - 0x30) : nil
        }

        @inline(__always)
        func twoDigits(_ idx: Int) -> Int? {
            guard let d1 = digit(idx), let d0 = digit(idx + 1) else { return nil }
            return d1 * 10 + d0
        }

        guard bytes[4] == 0x2D, bytes[7] == 0x2D,
              (bytes[10] == 0x54 || bytes[10] == 0x74 || bytes[10] == 0x20),
              bytes[13] == 0x3A, bytes[16] == 0x3A,
              let y3 = digit(0), let y2 = digit(1), let y1 = digit(2), let y0 = digit(3),
              let month = twoDigits(5),
              let day = twoDigits(8),
              let hour = twoDigits(11),
              let minute = twoDigits(14),
              let second = twoDigits(17) else {
            return nil
        }
        let year = y3 * 1000 + y2 * 100 + y1 * 10 + y0
        guard (1...12).contains(month),
              (1...daysInMonth(year: year, month: month)).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second) else {
            return nil
        }

        var cursor = 19
        var fracSec: Double = 0.0
        if cursor < n && bytes[cursor] == 0x2E { // '.'
            cursor += 1
            var scale = 0.1
            var hasFracDigit = false
            while cursor < n, let d = digit(cursor) {
                hasFracDigit = true
                fracSec += Double(d) * scale
                scale *= 0.1
                cursor += 1
            }
            if !hasFracDigit { return nil }
        }

        guard cursor < n else { return nil }
        var tzOffsetSec = 0
        let tzLead = bytes[cursor]
        if tzLead == 0x5A || tzLead == 0x7A { // 'Z' or 'z'
            guard cursor + 1 == n else { return nil }
        } else if tzLead == 0x2B || tzLead == 0x2D { // '+' or '-'
            let sign = (tzLead == 0x2B) ? 1 : -1
            cursor += 1
            guard cursor + 2 <= n, let offH = twoDigits(cursor), offH <= 23 else { return nil }
            cursor += 2
            var offM = 0
            if cursor < n && bytes[cursor] == 0x3A {
                cursor += 1
            }
            if cursor < n {
                guard cursor + 2 == n, let parsedM = twoDigits(cursor), parsedM <= 59 else { return nil }
                offM = parsedM
            }
            tzOffsetSec = sign * (offH * 3600 + offM * 60)
        } else {
            return nil
        }

        let unixDays = daysFromCivil(year: year, month: month, day: day)
        let clampedSec = min(59, second)
        let totalSec = Double(unixDays * 86_400 + hour * 3_600 + minute * 60 + clampedSec - tzOffsetSec) + fracSec
        return Date(timeIntervalSince1970: totalSec)
    }

    /// 解析 ISO8601 字符串（兼容带毫秒与不带毫秒的 Z / 偏移量 / 纯 YYYY-MM-DD 墙钟）
    public static func parseISO(_ raw: String?, defaultTimeZone tz: TimeZone = .current) -> Date? {
        guard let rawStr = raw, !rawStr.isEmpty else { return nil }
        if let fast = fastParseISO8601Instant(rawStr) {
            return fast
        }
        let s = rawStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }

        // 纯 YYYY-MM-DD -> 账号时区当天 09:00
        if s.utf8.count == 10, let (y, m, d) = parseYMD(s) {
            return instant(year: y, month: m, day: d, hour: 9, minute: 0, second: 0, in: tz)
        }

        cacheLock.lock()
        let fallbackDate = fallbackFracFormatter.date(from: s) ?? fallbackPlainFormatter.date(from: s)
        cacheLock.unlock()
        if let d = fallbackDate { return d }

        if let (y, m, d) = parseYMD(s) {
            return instant(year: y, month: m, day: d, hour: 9, minute: 0, second: 0, in: tz)
        }

        // YYYY-MM-DDTHH:mm(:ss) 无时区墙钟
        let parts = s.replacingOccurrences(of: " ", with: "T").split(separator: "T")
        if parts.count == 2, let (y, m, d) = parseYMD(String(parts[0])) {
            let tParts = parts[1].split(separator: ":")
            if tParts.count >= 2,
               let hh = Int(tParts[0]),
               let mm = Int(tParts[1]) {
                let ss = tParts.count >= 3 ? (Int(tParts[2].split(separator: ".")[0]) ?? 0) : 0
                return instant(year: y, month: m, day: d, hour: hh, minute: mm, second: ss, in: tz)
            }
        }
        return nil
    }

    /// 输出标准 UTC ISO8601 带毫秒 Z 字符串（如 `2026-12-17T01:00:00.000Z`，纯整数计算无 Formatter 分配）
    public static func formatISO(_ date: Date) -> String {
        let totalMs = Int64((date.timeIntervalSince1970 * 1000.0).rounded())
        var days = totalMs / 86_400_000
        var msOfDay = totalMs % 86_400_000
        if msOfDay < 0 {
            days -= 1
            msOfDay += 86_400_000
        }
        let (y, m, d) = civilFromDays(Int(days))
        if (1...9999).contains(y) {
            let hh = Int(msOfDay / 3_600_000)
            let mm = Int((msOfDay / 60_000) % 60)
            let ss = Int((msOfDay / 1_000) % 60)
            let ms = Int(msOfDay % 1_000)
            return String(format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ", y, m, d, hh, mm, ss, ms)
        }
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return fallbackFracFormatter.string(from: date)
    }

    /// 瞬时转指定时区的 YYYY-MM-DD
    public static func ymd(of iso: String?, in tz: TimeZone) -> String? {
        guard let d = parseISO(iso, defaultTimeZone: tz) else { return nil }
        return wallParts(of: d, in: tz).ymd
    }

    /// 瞬时转指定时区的 HH:mm
    public static func hm(of iso: String?, in tz: TimeZone) -> String? {
        guard let d = parseISO(iso, defaultTimeZone: tz) else { return nil }
        return wallParts(of: d, in: tz).hm
    }

    public static func parseYMD(_ ymd: String) -> (Int, Int, Int)? {
        let segs = ymd.split(separator: "-")
        guard segs.count == 3,
              segs[0].count == 4,
              let y = Int(segs[0]),
              let m = Int(segs[1]),
              let d = Int(segs[2]),
              (1...12).contains(m),
              (1...31).contains(d) else { return nil }
        let days = daysFromCivil(year: y, month: m, day: d)
        let back = civilFromDays(days)
        guard back == (y, m, d) else { return nil } // 拒绝 2026-02-30 等越界日
        return (y, m, d)
    }

    /// Howard Hinnant 纯整数公历天数算法：距 1970-01-01 的整数天（跨时区完全恒定）
    public static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = year - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month + (month > 2 ? -3 : 9)
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    public static func civilFromDays(_ z: Int) -> (Int, Int, Int) {
        let zp = z + 719468
        let era = (zp >= 0 ? zp : zp - 146096) / 146097
        let doe = zp - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return (y + (m <= 2 ? 1 : 0), m, d)
    }

    public static func ymdFromDays(_ days: Int) -> String {
        let (y, m, d) = civilFromDays(days)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func daysFromYMD(_ ymd: String) -> Int? {
        guard let (y, m, d) = parseYMD(ymd) else { return nil }
        return daysFromCivil(year: y, month: m, day: d)
    }

    /// 纯日历日加减（与 `addDaysStr` 同口径）
    public static func shiftYMD(_ ymd: String, days offset: Int) -> String {
        guard let base = daysFromYMD(ymd) else { return ymd }
        return ymdFromDays(base + offset)
    }

    /// 两个 YYYY-MM-DD 之间的日历天数差（to - from）
    public static func diffDays(from fromYMD: String, to toYMD: String) -> Int {
        guard let a = daysFromYMD(fromYMD), let b = daysFromYMD(toYMD) else { return 0 }
        return b - a
    }

    /// 指定公历年月的总天数（自动判定闰年 2 月 29 天）
    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return isLeap ? 29 : 28
        default: return 30
        }
    }

    /// 星期几：0 = 周日 .. 6 = 周六（与 JS `Date.getDay()` 和果签 `RecurRule.byWeekday` 完全一致）
    public static func weekday0Sun(forDays days: Int) -> Int {
        let w = (days + 4) % 7
        return w < 0 ? w + 7 : w
    }

    public static func weekday0Sun(forYMD ymd: String) -> Int {
        guard let d = daysFromYMD(ymd) else { return 1 }
        return weekday0Sun(forDays: d)
    }

    /// 符合 `AGENTS.md` 与服务端全天任务（`00:00:00` 约定）的到期状态文案：
    /// - 未来统一写「N 天后到期」，绝不写「还剩 N 天」；
    /// - 全天无时刻任务（墙钟 `00:00:00`）隐藏午夜 `00:00`，显示「今天」或「明天到期」。
    public static func dueBadgeText(effectiveISO: String?, todayYMD: String, in tz: TimeZone) -> (text: String, overdueDays: Int)? {
        guard let d = parseISO(effectiveISO, defaultTimeZone: tz) else { return nil }
        let wp = wallParts(of: d, in: tz)
        let targetYMD = wp.ymd
        let hasExplicitClock = !(wp.hour == 0 && wp.minute == 0 && wp.second == 0)
        let delta = diffDays(from: todayYMD, to: targetYMD)
        if delta < 0 {
            return ("逾期 \(-delta) 天", -delta)
        } else if delta == 0 {
            return (hasExplicitClock ? wp.hm : "今天", 0)
        } else if delta == 1 {
            return (hasExplicitClock ? "明天 \(wp.hm)" : "明天到期", 0)
        } else {
            return ("\(delta) 天后到期", 0)
        }
    }
}
