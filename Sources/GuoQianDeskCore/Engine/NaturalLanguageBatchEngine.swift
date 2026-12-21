import Foundation

/// 「灵犀拟签」离线多句段落拆解、上下文日期锚点继承、启发式步骤分解与空闲时间盒排程引擎。
/// 无需联网、无需配置任何大模型密钥即可毫秒级运行；同时作为 `AiAssistantClient` 的无感兜底底座。
public enum NaturalLanguageBatchEngine {

    // MARK: - 1. 多句自然语言段落 -> 拟建任务列表（含跨句日期继承与缩进子任务收拢）

    public static func parseBatch(
        rawText: String,
        lists: [TaskList],
        tags: [TaskTag],
        in tz: TimeZone,
        now: Date = Date()
    ) -> [ProposedTaskDraft] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        var results: [ProposedTaskDraft] = []
        var runningContextDayYMD: String?

        for line in rawLines {
            let trimmedRight = line.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
            if trimmedRight.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            // 识别缩进子任务行（前导 >=2 空格/Tab + 项目符号，或显式 `└` / `├` / `子任务:`）
            if !results.isEmpty, let subTitle = extractIndentedSubtask(from: trimmedRight) {
                results[results.count - 1].subtasks.append(subTitle)
                continue
            }

            let clauses = splitTopLevelLineIntoClauses(trimmedRight)
            for clause in clauses {
                let cleanedClause = stripLeadingBulletOrNumber(clause)
                if cleanedClause.isEmpty { continue }

                // 检查单行内附带的括号或冒号拆解步骤，如：`准备项目答辩（整理图表、撰写讲稿、计时演练）`
                let (headText, inlineSubs) = extractInlineParentheticalStepsIfGoal(cleanedClause)

                let parsed = QuickCaptureParser.parse(
                    raw: headText,
                    lists: lists,
                    tags: tags,
                    in: tz,
                    now: now,
                    contextDayYMD: runningContextDayYMD
                )
                if let explicitDay = parsed.explicitDateYMD {
                    runningContextDayYMD = explicitDay
                }

                let inferredFruit = parsed.fruitKind ?? inferFruitKind(
                    title: parsed.title,
                    hasRecur: parsed.recur != nil,
                    hasSubtasks: !inlineSubs.isEmpty
                )
                let resolvedListID = parsed.listId ?? lists.first(where: { $0.kind.fruit == inferredFruit })?.id

                results.append(ProposedTaskDraft(
                    selected: true,
                    title: parsed.title,
                    fruitKind: inferredFruit,
                    listId: resolvedListID,
                    planISO: parsed.planISO,
                    dueISO: parsed.dueISO,
                    reminderISO: parsed.reminderISO,
                    remindOffsetMin: parsed.remindOffsetMin,
                    durationMin: parsed.durationMin,
                    priority: parsed.priority,
                    tagNames: parsed.tagNames,
                    subtasks: inlineSubs
                ))
            }
        }

        return Array(results.prefix(20))
    }

    private static func extractIndentedSubtask(from line: String) -> String? {
        let leadingSpaces = line.prefix { $0 == " " || $0 == "\t" }
        let body = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("└") || body.hasPrefix("├") || body.hasPrefix("子步骤:") || body.hasPrefix("子步骤：") || body.hasPrefix("子任务:") || body.hasPrefix("子任务：") {
            let stripped = body.replacingOccurrences(
                of: #"^(?:[└├]\s*─*\s*|子(?:步骤|任务)[:：]\s*)"#,
                with: "",
                options: .regularExpression
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return stripped.isEmpty ? nil : stripped
        }
        let indentWidth = leadingSpaces.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
        if indentWidth >= 2 {
            let stripped = stripLeadingBulletOrNumber(body)
            return stripped.isEmpty ? nil : stripped
        }
        return nil
    }

    private static func splitTopLevelLineIntoClauses(_ line: String) -> [String] {
        // 先将口语承接词与分号/句号统一为切分边界（避免切碎小数点如 1.5h 或时间 14:30）
        var work = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let connectors = ["；另外", "，另外", ",另外", "；还有", "，还有", "；顺便", "，顺便", "；同时", "，同时"]
        for c in connectors {
            work = work.replacingOccurrences(of: c, with: "；")
        }

        var parts: [String] = []
        var buf = ""
        let chars = Array(work)
        var parenDepth = 0

        for i in 0..<chars.count {
            let ch = chars[i]
            if ch == "(" || ch == "（" || ch == "[" || ch == "【" {
                parenDepth += 1
                buf.append(ch)
                continue
            }
            if ch == ")" || ch == "）" || ch == "]" || ch == "】" {
                parenDepth = max(0, parenDepth - 1)
                buf.append(ch)
                continue
            }
            if parenDepth == 0 && (ch == "；" || ch == ";" || ch == "。") {
                let candidate = buf.trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty { parts.append(candidate) }
                buf = ""
                continue
            }
            // 逗号后紧跟明确时段/日期词（如 `"明早9点开组会，下午3点改实验图，晚上8点跑消融"`）时智能断句
            if parenDepth == 0 && (ch == "，" || ch == ",") {
                let rest = String(chars[(i + 1)...]).trimmingCharacters(in: .whitespaces)
                if startsWithTimeOrScheduleAnchor(rest) && !buf.trimmingCharacters(in: .whitespaces).isEmpty {
                    let candidate = buf.trimmingCharacters(in: .whitespacesAndNewlines)
                    // 若前半句只是一个裸日期头（如 `"明天，上午9点开会"`），则保留合并而非拆出孤立日期词
                    if !isBareDatePrefixOnly(candidate) {
                        parts.append(candidate)
                        buf = ""
                        continue
                    }
                }
            }
            buf.append(ch)
        }
        let tail = buf.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    private static func startsWithTimeOrScheduleAnchor(_ s: String) -> Bool {
        let prefixes = [
            "今天", "明天", "后天", "大后天", "今晚", "明早", "明晚",
            "早上", "上午", "中午", "下午", "傍晚", "晚上", "凌晨",
            "周一", "周二", "周三", "周四", "周五", "周六", "周日", "周天",
            "下周", "本周", "这周", "每天", "每周", "每月", "工作日", "法定工作日", "截止"
        ]
        if prefixes.contains(where: { s.hasPrefix($0) }) { return true }
        return s.range(of: #"^\d{1,2}(?:[:点号月/-])"#, options: .regularExpression) != nil
    }

    private static func isBareDatePrefixOnly(_ s: String) -> Bool {
        let bare = Set(["今天", "明天", "后天", "大后天", "本周", "下周", "周一", "周二", "周三", "周四", "周五", "周六", "周日"])
        return bare.contains(s)
    }

    private static func stripLeadingBulletOrNumber(_ s: String) -> String {
        s.replacingOccurrences(
            of: #"^\s*(?:[\-\*•·▪▸►]|(?:\(\d{1,2}\)|（\d{1,2}）|\d{1,2}[\.、\)）]|[①②③④⑤⑥⑦⑧⑨⑩]))\s*"#,
            with: "",
            options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractInlineParentheticalStepsIfGoal(_ s: String) -> (String, [String]) {
        let ns = s as NSString
        // 优先匹配句中或句尾括号内的顿号/逗号分步清单，同时完整保留括号后的提醒/标签/优先级词法给 QuickCaptureParser
        if let parenRegex = try? NSRegularExpression(pattern: #"[\(（]([^()（）]{4,160}?[、/，,][^()（）]{2,160}?)[\)）]"#),
           let pm = parenRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
           pm.numberOfRanges >= 2 {
            let inner = ns.substring(with: pm.range(at: 1))
            let rawItems = inner
                .components(separatedBy: CharacterSet(charactersIn: "、/，,"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 && $0.count <= 40 }
            if rawItems.count >= 2 && rawItems.count <= 8 {
                let before = ns.substring(to: pm.range.location).trimmingCharacters(in: .whitespaces)
                let after = ns.substring(from: pm.range.location + pm.range.length).trimmingCharacters(in: .whitespaces)
                let combinedHead = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
                if combinedHead.count >= 2 {
                    return (combinedHead, rawItems)
                }
            }
        }

        // 其次匹配非时间冒号后的分步列表（如 `准备项目答辩：整理图表、撰写讲稿、计时演练`）
        if let colonRegex = try? NSRegularExpression(pattern: #"^(.{3,40}?)(?<!\d)[:：]([^()（）]{4,140}?[、/，,][^()（）]{2,140}?)$"#),
           let cm = colonRegex.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
           cm.numberOfRanges >= 3 {
            let head = ns.substring(with: cm.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let inner = ns.substring(with: cm.range(at: 2))
            let rawItems = inner
                .components(separatedBy: CharacterSet(charactersIn: "、/，,"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 2 && $0.count <= 40 }
            if rawItems.count >= 2 && rawItems.count <= 8 {
                return (head, rawItems)
            }
        }
        return (s, [])
    }

    public static func inferFruitKind(title: String, hasRecur: Bool, hasSubtasks: Bool) -> FruitKind {
        if hasRecur { return .tennis }
        if hasSubtasks { return .tanghulu }
        let projectKeywords = [
            "答辩", "论文", "实验", "报告", "开发", "设计", "方案", "初稿", "终稿",
            "评审", "重构", "项目", "汇报", "PPT", "ppt", "章节", "投稿", "复盘", "调研"
        ]
        if projectKeywords.contains(where: { title.contains($0) }) {
            return .tanghulu
        }
        return .bread
    }

    // MARK: - 2. 离线启发式大目标步骤拆解（未配置大模型时的零延迟兜底）

    public static func heuristicDecompose(title: String, notes: String = "") -> [DecomposeStepItem] {
        let noteItems = notes
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: CharacterSet(charactersIn: "\n；;"))
            .map { stripLeadingBulletOrNumber($0) }
            .filter { $0.count >= 2 && $0.count <= 60 }
        if noteItems.count >= 2 {
            return Array(noteItems.prefix(8)).map { DecomposeStepItem(title: $0, durationMin: 25) }
        }

        let lower = title.lowercased()
        if title.contains("答辩") || title.contains("汇报") || lower.contains("ppt") || title.contains("演讲") {
            return [
                DecomposeStepItem(title: "梳理核心结论大纲与页面骨架", durationMin: 25),
                DecomposeStepItem(title: "汇总关键数据图表与对比素材", durationMin: 40),
                DecomposeStepItem(title: "完成幻灯片主视觉排版与逐页讲稿", durationMin: 45),
                DecomposeStepItem(title: "完整计时试讲演练并准备问答预案", durationMin: 30)
            ]
        }
        if title.contains("论文") || title.contains("投稿") || title.contains("撰写") || title.contains("报告") {
            return [
                DecomposeStepItem(title: "列定章节结构提纲与核心论点", durationMin: 25),
                DecomposeStepItem(title: "核对实验数据、图表编号与引用文献", durationMin: 35),
                DecomposeStepItem(title: "专注完成核心段落初稿撰写", durationMin: 50),
                DecomposeStepItem(title: "通读润色措辞与格式规范终检", durationMin: 25)
            ]
        }
        if title.contains("开发") || title.contains("代码") || title.contains("修复") || title.contains("上线") || title.contains("发布") {
            return [
                DecomposeStepItem(title: "确认接口契约、数据边界与改动范围", durationMin: 20),
                DecomposeStepItem(title: "实现核心逻辑与交互状态流转", durationMin: 45),
                DecomposeStepItem(title: "补齐边界单元测试与回归自检", durationMin: 30),
                DecomposeStepItem(title: "打包验收并整理变更说明", durationMin: 20)
            ]
        }
        if title.contains("考试") || title.contains("复习") || title.contains("备考") {
            return [
                DecomposeStepItem(title: "盘点考纲重点章节与薄弱清单", durationMin: 20),
                DecomposeStepItem(title: "精读核心知识点并整理速记卡片", durationMin: 45),
                DecomposeStepItem(title: "限时完成一套真题/习题演练", durationMin: 45),
                DecomposeStepItem(title: "复盘错题原因并归档易错点", durationMin: 25)
            ]
        }

        let shortGoal = String(title.prefix(14))
        return [
            DecomposeStepItem(title: "明确「\(shortGoal)」交付标准与所需材料", durationMin: 15),
            DecomposeStepItem(title: "推进「\(shortGoal)」核心主体第一阶段", durationMin: 40),
            DecomposeStepItem(title: "核查关键细节、补齐缺漏项", durationMin: 25),
            DecomposeStepItem(title: "收尾定稿并完成归档确认", durationMin: 15)
        ]
    }

    // MARK: - 3. 晨间离线智能空闲时间盒排程器（SmartSlotPacker）

    public static func packSmartDailySlots(
        dateYMD: String,
        tasksOnOrForDay: [TaskItem],
        icsEvents: [SubscribedCalendarEvent],
        todayYMD: String,
        in tz: TimeZone,
        now: Date = Date()
    ) -> [DailyPlanSlot] {
        var busyIntervals: [(start: Int, end: Int, label: String)] = []
        var fixedSlots: [DailyPlanSlot] = []

        // 1. 收集外部 ICS 当日非全天忙碌区间
        for ev in icsEvents where !ev.all_day {
            guard let sDate = TimeZoneHelper.parseISO(ev.start_iso, defaultTimeZone: tz),
                  let eDate = TimeZoneHelper.parseISO(ev.end_iso, defaultTimeZone: tz) else { continue }
            let sw = TimeZoneHelper.wallParts(of: sDate, in: tz)
            let ew = TimeZoneHelper.wallParts(of: eDate, in: tz)
            guard sw.ymd == dateYMD || ew.ymd == dateYMD else { continue }
            let sMin = sw.ymd < dateYMD ? 0 : (sw.hour * 60 + sw.minute)
            let eMin = ew.ymd > dateYMD ? 1440 : max(sMin + 15, ew.hour * 60 + ew.minute)
            busyIntervals.append((sMin, eMin, ev.summary))
        }

        // 2. 区分已定具体钟点的任务（保留原位）与待排不限时任务
        var untimedCandidates: [TaskItem] = []
        for task in tasksOnOrForDay where task.status == .pending && task.parent_id == nil && !task.isSyntheticCompletionRow {
            if let eff = task.effectiveISO,
               let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: tz) {
                let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
                let hasClock = !(wp.hour == 0 && wp.minute == 0 && wp.second == 0)
                if wp.ymd == dateYMD && hasClock {
                    let sMin = wp.hour * 60 + wp.minute
                    let dur = max(15, min(240, task.duration_min ?? 30))
                    let eMin = min(23 * 60 + 45, sMin + dur)
                    busyIntervals.append((sMin, eMin, task.title))
                    fixedSlots.append(DailyPlanSlot(
                        selected: false, // 已定时刻默认不重复改动
                        taskId: task.realTaskID,
                        title: task.title,
                        startHM: formatHM(sMin),
                        endHM: formatHM(eMin),
                        reason: "保留既有定点安排"
                    ))
                    continue
                }
            }
            if task.recur == nil {
                untimedCandidates.append(task)
            }
        }

        // 按「逾期天数 -> 优先级火候 -> 糖葫芦核心项目 -> 原顺序」排序
        untimedCandidates.sort { a, b in
            let aOd = overdueDays(of: a, todayYMD: todayYMD, in: tz)
            let bOd = overdueDays(of: b, todayYMD: todayYMD, in: tz)
            if aOd != bOd { return aOd > bOd }
            if a.priority != b.priority { return a.priority > b.priority }
            let aProj = a.fruitKind == .tanghulu ? 1 : 0
            let bProj = b.fruitKind == .tanghulu ? 1 : 0
            if aProj != bProj { return aProj > bProj }
            return a.sort_order < b.sort_order
        }

        // 计算起始排布分钟（若为今天，从当前时刻向上取整 15m 起排，且不早于 08:30；深夜 >=22:45 回落全天排布以免夜间打开空白）
        var cursorMin = 9 * 60
        var dayLimitMin = 21 * 60 + 30
        if dateYMD == todayYMD {
            let wp = TimeZoneHelper.wallParts(of: now, in: tz)
            let roundedNow = ((wp.hour * 60 + wp.minute + 14) / 15) * 15
            if roundedNow >= 22 * 60 + 45 {
                cursorMin = 9 * 60
                dayLimitMin = 23 * 60 + 30
            } else {
                cursorMin = max(8 * 60 + 30, roundedNow)
                dayLimitMin = max(21 * 60 + 30, min(23 * 60 + 45, cursorMin + 180))
            }
        }
        var continuousPackedMin = 0
        var proposed: [DailyPlanSlot] = []

        for task in untimedCandidates.prefix(12) {
            let dur = snap15(max(15, min(180, task.duration_min ?? (task.fruitKind == .tanghulu ? 45 : 30))))
            if continuousPackedMin >= 90 {
                cursorMin += 15 // 每连续专注 90 分钟自动留出 15 分钟茶歇留白
                continuousPackedMin = 0
            }
            guard let slotStart = findNextFreeStart(
                from: cursorMin,
                duration: dur,
                limit: dayLimitMin,
                busy: busyIntervals
            ) else {
                continue
            }
            let slotEnd = slotStart + dur
            busyIntervals.append((slotStart, slotEnd, task.title))
            cursorMin = slotEnd
            continuousPackedMin += dur

            let od = overdueDays(of: task, todayYMD: todayYMD, in: tz)
            let reason: String
            if od > 0 {
                reason = "积压 \(od) 天优先清酸，避开已有会议空窗"
            } else if task.priority >= 2 {
                reason = "急件优先卡位最近整块空闲时段"
            } else if task.fruitKind == .tanghulu {
                reason = "项目主线任务，安排完整专注时间盒"
            } else {
                reason = "穿插填入日程空隙，节奏张弛有度"
            }

            proposed.append(DailyPlanSlot(
                selected: true,
                taskId: task.realTaskID,
                title: task.title,
                startHM: formatHM(slotStart),
                endHM: formatHM(slotEnd),
                reason: reason
            ))
        }

        return (fixedSlots + proposed).sorted { $0.startHM < $1.startHM }
    }

    private static func findNextFreeStart(
        from startMin: Int,
        duration: Int,
        limit: Int,
        busy: [(start: Int, end: Int, label: String)]
    ) -> Int? {
        var candidate = ((startMin + 14) / 15) * 15
        while candidate + duration <= limit {
            if let hit = busy.first(where: { candidate < $0.end && (candidate + duration) > $0.start }) {
                candidate = ((hit.end + 14) / 15) * 15
            } else {
                return candidate
            }
        }
        return nil
    }

    private static func snap15(_ mins: Int) -> Int {
        max(15, ((mins + 7) / 15) * 15)
    }

    private static func formatHM(_ totalMinutes: Int) -> String {
        let clamped = max(0, min(23 * 60 + 59, totalMinutes))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    private static func overdueDays(of task: TaskItem, todayYMD: String, in tz: TimeZone) -> Int {
        guard let ymd = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz), ymd < todayYMD else { return 0 }
        return max(0, TimeZoneHelper.diffDays(from: ymd, to: todayYMD))
    }
}
