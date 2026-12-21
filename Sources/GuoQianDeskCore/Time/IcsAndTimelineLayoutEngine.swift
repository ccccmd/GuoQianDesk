import Foundation

/// RFC 5545 `.ics` 外部日历解析器（支持单次事件与 `RRULE` 周期课表/例会展开）
/// 与 `AGENTS.md` 双车道防重叠时段布局算法（1:1 同构上游 `web/src/utils/weekGrid.ts` `layoutColumnBlocks`）。
public enum IcsAndTimelineLayoutEngine {

    // MARK: - 1. 双车道时段冲突分道布局器（MAX_COLUMN_LANES = 2，百万分之一分钟精度防首尾相接误判）

    public struct TimelineInputBlock: Equatable, Sendable {
        public let startMinute: Double
        public let endMinute: Double

        public init(startMinute: Double, endMinute: Double) {
            self.startMinute = startMinute
            self.endMinute = max(startMinute, endMinute)
        }
    }

    public struct TimelineBlockPlacement: Equatable, Sendable {
        public let lane: Int
        public let totalLanes: Int
        public let folded: Bool
        public let hasConflict: Bool

        public init(lane: Int, totalLanes: Int, folded: Bool, hasConflict: Bool) {
            self.lane = lane
            self.totalLanes = totalLanes
            self.folded = folded
            self.hasConflict = hasConflict
        }
    }

    public struct FoldedClusterSummary: Equatable, Identifiable, Sendable {
        public var id: String { "\(lane):\(Int(startMinute)):\(count)" }
        public let lane: Int
        public let totalLanes: Int
        public let startMinute: Double
        public let endMinute: Double
        public let clusterEndMinute: Double
        public let count: Int
    }

    public struct TimelineColumnLayout: Equatable, Sendable {
        public let placements: [TimelineBlockPlacement]
        public let moreClusters: [FoldedClusterSummary]
    }

    public static func layoutColumnBlocks(
        _ blocks: [TimelineInputBlock],
        maxLanes: Int = 2
    ) -> TimelineColumnLayout {
        if blocks.isEmpty {
            return TimelineColumnLayout(placements: [], moreClusters: [])
        }
        let safeMaxLanes = max(1, maxLanes)
        func eps(_ x: Double) -> Double {
            (x * 1_000_000.0).rounded() / 1_000_000.0
        }

        struct IndexedItem {
            let start: Double
            let end: Double
            let index: Int
        }

        let ordered = blocks.enumerated().map { idx, b in
            let s = eps(b.startMinute)
            let e = eps(max(b.startMinute, b.endMinute))
            return IndexedItem(start: s, end: e, index: idx)
        }.sorted { a, b in
            if a.start != b.start { return a.start < b.start }
            if a.end != b.end { return a.end > b.end }
            return a.index < b.index
        }

        var placements = Array(
            repeating: TimelineBlockPlacement(lane: 0, totalLanes: 1, folded: false, hasConflict: false),
            count: blocks.count
        )
        var moreClusters: [FoldedClusterSummary] = []

        // 第一步：切分互不相交的重叠簇（首尾恰好相接 b.start >= clusterMaxEnd 不算重叠，各占整宽！）
        var clusters: [[IndexedItem]] = []
        var clusterMaxEnd = -1.0
        for item in ordered {
            if clusters.isEmpty || item.start >= clusterMaxEnd {
                clusters.append([item])
                clusterMaxEnd = item.end
            } else {
                clusters[clusters.count - 1].append(item)
                clusterMaxEnd = max(clusterMaxEnd, item.end)
            }
        }

        // 第二步：簇内贪心车道分配
        for cluster in clusters {
            var laneEnds: [Double] = []
            var assigned: [(item: IndexedItem, lane: Int)] = []

            for item in cluster {
                if let freeIdx = laneEnds.firstIndex(where: { $0 <= item.start }) {
                    laneEnds[freeIdx] = item.end
                    assigned.append((item, freeIdx))
                } else {
                    laneEnds.append(item.end)
                    assigned.append((item, laneEnds.count - 1))
                }
            }

            let overLimit = laneEnds.count > safeMaxLanes
            let conflictInCluster = laneEnds.count > 1
            let visibleLanes = min(laneEnds.count, safeMaxLanes)

            for entry in assigned {
                placements[entry.item.index] = TimelineBlockPlacement(
                    lane: min(entry.lane, safeMaxLanes - 1),
                    totalLanes: visibleLanes,
                    folded: overLimit && entry.lane >= safeMaxLanes - 1,
                    hasConflict: conflictInCluster
                )
            }

            if overLimit {
                let foldedItems = assigned.filter { $0.lane >= safeMaxLanes - 1 }
                if !foldedItems.isEmpty {
                    let minStart = foldedItems.map(\.item.start).min() ?? 0
                    let maxEnd = foldedItems.map(\.item.end).max() ?? minStart
                    let cEnd = cluster.map(\.end).max() ?? maxEnd
                    moreClusters.append(FoldedClusterSummary(
                        lane: safeMaxLanes - 1,
                        totalLanes: safeMaxLanes,
                        startMinute: minStart,
                        endMinute: maxEnd,
                        clusterEndMinute: cEnd,
                        count: foldedItems.count
                    ))
                }
            }
        }

        return TimelineColumnLayout(placements: placements, moreClusters: moreClusters)
    }

    // MARK: - 2. 零依赖 RFC 5545 `.ics` 解析器（支持折行、TZID、VALUE=DATE 全天与 RRULE 周期课表展开）

    public static func normalizeSubscriptionURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("webcal://") {
            return "https://" + trimmed.dropFirst("webcal://".count)
        }
        if trimmed.lowercased().hasPrefix("webcals://") {
            return "https://" + trimmed.dropFirst("webcals://".count)
        }
        return trimmed
    }

    public static func parseIcsEvents(
        icsText: String,
        subID: Int,
        sourceName: String,
        color: String,
        windowStart: Date,
        windowEnd: Date,
        fallbackTimeZone: TimeZone
    ) -> [SubscribedCalendarEvent] {
        let lines = unfoldIcsLines(icsText)
        var results: [SubscribedCalendarEvent] = []

        var inEvent = false
        var nestedDepth = 0
        var summary = ""
        var dtStart: (date: Date, allDay: Bool)?
        var dtEnd: (date: Date, allDay: Bool)?
        var durationSec: TimeInterval?
        var rruleRaw: String?

        for line in lines {
            let upper = line.uppercased()
            if upper == "BEGIN:VEVENT" {
                inEvent = true
                nestedDepth = 0
                summary = ""
                dtStart = nil
                dtEnd = nil
                durationSec = nil
                rruleRaw = nil
                continue
            }
            if upper == "END:VEVENT" {
                inEvent = false
                nestedDepth = 0
                if let startInfo = dtStart {
                    let computedEnd: Date
                    if let eInfo = dtEnd, eInfo.date >= startInfo.date {
                        computedEnd = eInfo.date
                    } else if let dSec = durationSec, dSec > 0 {
                        computedEnd = startInfo.date.addingTimeInterval(dSec)
                    } else if startInfo.allDay {
                        computedEnd = startInfo.date.addingTimeInterval(86400)
                    } else {
                        computedEnd = startInfo.date.addingTimeInterval(1800)
                    }
                    let eventDuration = max(0, computedEnd.timeIntervalSince(startInfo.date))
                    let cleanTitle = summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无标题日程）" : summary.trimmingCharacters(in: .whitespacesAndNewlines)

                    let occurrences = expandOccurrences(
                        start: startInfo.date,
                        duration: eventDuration,
                        allDay: startInfo.allDay,
                        rrule: rruleRaw,
                        windowStart: windowStart,
                        windowEnd: windowEnd,
                        tz: fallbackTimeZone
                    )
                    for occ in occurrences {
                        results.append(SubscribedCalendarEvent(
                            sub_id: subID,
                            source_name: sourceName,
                            color: color,
                            summary: cleanTitle,
                            start_iso: TimeZoneHelper.formatISO(occ.start),
                            end_iso: TimeZoneHelper.formatISO(occ.end),
                            all_day: startInfo.allDay
                        ))
                    }
                }
                continue
            }
            if !inEvent { continue }
            if upper.hasPrefix("BEGIN:") {
                nestedDepth += 1
                continue
            }
            if upper.hasPrefix("END:") {
                nestedDepth = max(0, nestedDepth - 1)
                continue
            }
            if nestedDepth > 0 { continue } // 忽略嵌套 VALARM 的 SUMMARY / TRIGGER

            guard let parsed = parseContentLine(line) else { continue }
            switch parsed.name {
            case "SUMMARY":
                summary = unescapeIcsText(parsed.value)
            case "DTSTART":
                dtStart = parseIcsDate(params: parsed.params, value: parsed.value, fallbackTZ: fallbackTimeZone)
            case "DTEND":
                dtEnd = parseIcsDate(params: parsed.params, value: parsed.value, fallbackTZ: fallbackTimeZone)
            case "DURATION":
                durationSec = parseIsoDurationSeconds(parsed.value)
            case "RRULE":
                rruleRaw = parsed.value
            default:
                break
            }
        }

        return results.sorted { $0.start_iso < $1.start_iso }
    }

    public static func unfoldIcsLines(_ text: String) -> [String] {
        let raw = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var out: [String] = []
        for line in raw {
            if (line.hasPrefix(" ") || line.hasPrefix("\t")), !out.isEmpty {
                out[out.count - 1] += String(line.dropFirst())
            } else {
                out.append(line)
            }
        }
        return out
    }

    private static func unescapeIcsText(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: "\n")
         .replacingOccurrences(of: "\\N", with: "\n")
         .replacingOccurrences(of: "\\,", with: ",")
         .replacingOccurrences(of: "\\;", with: ";")
         .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func parseContentLine(_ line: String) -> (name: String, params: [String: String], value: String)? {
        var inQuotes = false
        var colonIdx: String.Index?
        for idx in line.indices {
            let ch = line[idx]
            if ch == "\"" { inQuotes.toggle() }
            else if ch == ":" && !inQuotes {
                colonIdx = idx
                break
            }
        }
        guard let cIdx = colonIdx, cIdx > line.startIndex else { return nil }
        let head = String(line[..<cIdx])
        let val = String(line[line.index(after: cIdx)...])

        var segs: [String] = []
        var cur = ""
        inQuotes = false
        for ch in head {
            if ch == "\"" { inQuotes.toggle(); cur.append(ch) }
            else if ch == ";" && !inQuotes { segs.append(cur); cur = "" }
            else { cur.append(ch) }
        }
        segs.append(cur)

        var params: [String: String] = [:]
        for seg in segs.dropFirst() {
            if let eq = seg.firstIndex(of: "=") {
                let k = seg[..<eq].trimmingCharacters(in: .whitespaces).uppercased()
                var v = seg[seg.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if v.count >= 2 && v.hasPrefix("\"") && v.hasSuffix("\"") {
                    v = String(v.dropFirst().dropLast())
                }
                params[k] = v
            }
        }
        return (segs[0].trimmingCharacters(in: .whitespaces).uppercased(), params, val)
    }

    private static func parseIcsDate(
        params: [String: String],
        value: String,
        fallbackTZ: TimeZone
    ) -> (date: Date, allDay: Bool)? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let vType = (params["VALUE"] ?? (v.contains("T") ? "DATE-TIME" : "DATE")).uppercased()
        if vType == "DATE" {
            guard v.count == 8,
                  let y = Int(v.prefix(4)),
                  let m = Int(v.dropFirst(4).prefix(2)),
                  let d = Int(v.suffix(2)),
                  TimeZoneHelper.parseYMD(String(format: "%04d-%02d-%02d", y, m, d)) != nil else { return nil }
            let utc = TimeZone(secondsFromGMT: 0)!
            return (TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, second: 0, in: utc), true)
        }

        let isUTC = v.uppercased().hasSuffix("Z")
        let digits = isUTC ? String(v.dropLast()) : v
        let parts = digits.split(separator: "T")
        guard parts.count == 2,
              parts[0].count == 8,
              parts[1].count >= 4,
              let y = Int(parts[0].prefix(4)),
              let m = Int(parts[0].dropFirst(4).prefix(2)),
              let d = Int(parts[0].suffix(2)),
              let hh = Int(parts[1].prefix(2)),
              let mm = Int(parts[1].dropFirst(2).prefix(2)) else { return nil }
        let ss = parts[1].count >= 6 ? (Int(parts[1].dropFirst(4).prefix(2)) ?? 0) : 0
        guard (0...23).contains(hh), (0...59).contains(mm) else { return nil }

        if isUTC {
            let utc = TimeZone(secondsFromGMT: 0)!
            return (TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, second: min(59, ss), in: utc), false)
        }
        let tz = params["TZID"].flatMap { TimeZone(identifier: $0) } ?? fallbackTZ
        return (TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, second: min(59, ss), in: tz), false)
    }

    private static func parseIsoDurationSeconds(_ raw: String) -> TimeInterval? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard s.hasPrefix("P") else { return nil }
        var total: TimeInterval = 0
        if let regex = try? NSRegularExpression(pattern: #"(\d+)([WDHMS])"#) {
            let ns = s as NSString
            for m in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                guard let val = Double(ns.substring(with: m.range(at: 1))) else { continue }
                let unit = ns.substring(with: m.range(at: 2))
                switch unit {
                case "W": total += val * 7 * 86400
                case "D": total += val * 86400
                case "H": total += val * 3600
                case "M": total += val * 60
                case "S": total += val
                default: break
                }
            }
        }
        return total > 0 ? total : nil
    }

    private static func expandOccurrences(
        start: Date,
        duration: TimeInterval,
        allDay: Bool,
        rrule: String?,
        windowStart: Date,
        windowEnd: Date,
        tz: TimeZone
    ) -> [(start: Date, end: Date)] {
        func overlaps(_ s: Date, _ e: Date) -> Bool {
            e > s ? (s < windowEnd && e > windowStart) : (s >= windowStart && s < windowEnd)
        }

        guard let ruleStr = rrule?.trimmingCharacters(in: .whitespacesAndNewlines), !ruleStr.isEmpty else {
            let end = start.addingTimeInterval(duration)
            return overlaps(start, end) ? [(start, end)] : []
        }

        var kv: [String: String] = [:]
        for part in ruleStr.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                kv[pair[0].uppercased()] = String(pair[1]).uppercased()
            }
        }
        guard let freq = kv["FREQ"] else {
            let end = start.addingTimeInterval(duration)
            return overlaps(start, end) ? [(start, end)] : []
        }
        let interval = max(1, kv["INTERVAL"].flatMap(Int.init) ?? 1)
        let maxCount = min(400, kv["COUNT"].flatMap(Int.init) ?? 400)
        let untilDate = kv["UNTIL"].flatMap { parseIcsDate(params: [:], value: $0, fallbackTZ: tz)?.date }

        let byDayMap: [String: Int] = ["SU": 0, "MO": 1, "TU": 2, "WE": 3, "TH": 4, "FR": 5, "SA": 6]
        let byWeekdays: [Int]? = kv["BYDAY"].map { rawDays in
            rawDays.split(separator: ",").compactMap { tok in
                let suffix2 = String(tok.suffix(2))
                return byDayMap[suffix2]
            }
        }

        let effectiveTZ = allDay ? TimeZone(secondsFromGMT: 0)! : tz
        let startWP = TimeZoneHelper.wallParts(of: start, in: effectiveTZ)
        var out: [(start: Date, end: Date)] = []
        var emittedTotal = 0

        if freq == "WEEKLY", let days = byWeekdays, !days.isEmpty {
            let startDow = TimeZoneHelper.weekday0Sun(forYMD: startWP.ymd)
            let mondayOffset = startDow == 0 ? -6 : (1 - startDow)
            var weekMondayYMD = TimeZoneHelper.shiftYMD(startWP.ymd, days: mondayOffset)
            let sortedDays = days.sorted { ($0 == 0 ? 7 : $0) < ($1 == 0 ? 7 : $1) }

            for _ in 0..<260 {
                for wd in sortedDays {
                    let offsetFromMonday = wd == 0 ? 6 : (wd - 1)
                    let occYMD = TimeZoneHelper.shiftYMD(weekMondayYMD, days: offsetFromMonday)
                    if occYMD < startWP.ymd { continue }
                    guard let (oy, om, od) = TimeZoneHelper.parseYMD(occYMD) else { continue }
                    let occStart = TimeZoneHelper.instant(year: oy, month: om, day: od, hour: startWP.hour, minute: startWP.minute, second: startWP.second, in: effectiveTZ)
                    if let u = untilDate, occStart > u { return out }
                    if occStart >= windowEnd { return out }
                    emittedTotal += 1
                    let occEnd = occStart.addingTimeInterval(duration)
                    if overlaps(occStart, occEnd) {
                        out.append((occStart, occEnd))
                    }
                    if emittedTotal >= maxCount { return out }
                }
                weekMondayYMD = TimeZoneHelper.shiftYMD(weekMondayYMD, days: 7 * interval)
            }
            return out
        }

        var cursorYMD = startWP.ymd
        var stepIdx = 0
        while emittedTotal < maxCount && stepIdx < 400 {
            guard let (cy, cm, cd) = TimeZoneHelper.parseYMD(cursorYMD) else { break }
            let occStart = TimeZoneHelper.instant(year: cy, month: cm, day: cd, hour: startWP.hour, minute: startWP.minute, second: startWP.second, in: effectiveTZ)
            if let u = untilDate, occStart > u { break }
            if occStart >= windowEnd { break }

            emittedTotal += 1
            let occEnd = occStart.addingTimeInterval(duration)
            if overlaps(occStart, occEnd) {
                out.append((occStart, occEnd))
            }

            stepIdx += 1
            switch freq {
            case "DAILY":
                cursorYMD = TimeZoneHelper.shiftYMD(cursorYMD, days: interval)
            case "WEEKLY":
                cursorYMD = TimeZoneHelper.shiftYMD(cursorYMD, days: 7 * interval)
            case "MONTHLY":
                let totalMonths = (startWP.year * 12 + (startWP.month - 1)) + stepIdx * interval
                let ny = totalMonths / 12
                let nm = (totalMonths % 12) + 1
                let nd = min(startWP.day, TimeZoneHelper.daysInMonth(year: ny, month: nm))
                cursorYMD = String(format: "%04d-%02d-%02d", ny, nm, nd)
            case "YEARLY":
                let ny = startWP.year + stepIdx * interval
                let nd = min(startWP.day, TimeZoneHelper.daysInMonth(year: ny, month: startWP.month))
                cursorYMD = String(format: "%04d-%02d-%02d", ny, startWP.month, nd)
            default:
                return out
            }
        }
        return out
    }
}
