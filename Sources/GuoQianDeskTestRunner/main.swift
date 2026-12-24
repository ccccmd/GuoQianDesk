import Foundation
import GuoQianDeskCore
import SQLite3

private var passedAssertions = 0
private var failedAssertions = 0

func expect(_ condition: @autoclosure () throws -> Bool, _ message: String, file: String = #fileID, line: Int = #line) rethrows {
    if try condition() {
        passedAssertions += 1
    } else {
        failedAssertions += 1
        FileHandle.standardError.write(Data("✗ ASSERTION FAILED [\(file):\(line)]: \(message)\n".utf8))
    }
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: String = #fileID, line: Int = #line) {
    if actual == expected {
        passedAssertions += 1
    } else {
        failedAssertions += 1
        FileHandle.standardError.write(Data("✗ ASSERTION FAILED [\(file):\(line)]: \(message) — got \(actual), expected \(expected)\n".utf8))
    }
}

// MARK: - Suite 1: 时区换算、全天徽标与到期文案规矩

func runTimeZoneSuite() {
    print("==> [1/7] Running TimeZone, All-Day & Due Badge Suite...")
    let shanghai = TimeZone(identifier: "Asia/Shanghai")!
    let la = TimeZone(identifier: "America/Los_Angeles")!

    expect(TimeZoneHelper.parseYMD("2026-02-30") == nil, "2026-02-30 should be rejected")
    expect(TimeZoneHelper.parseYMD("2026-12-17") != nil, "2026-12-17 should be valid")

    let instant = TimeZoneHelper.parseISO("2026-11-25T18:00:00.000Z")!
    expectEqual(TimeZoneHelper.wallParts(of: instant, in: shanghai).ymd, "2026-11-26", "Shanghai date")
    expectEqual(TimeZoneHelper.wallParts(of: instant, in: la).ymd, "2026-11-25", "LA date")

    // AGENTS.md 铁律：未来到期写「N 天后到期」，绝不写「还剩 N 天」
    let futureISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 26, hour: 9, minute: 0, in: shanghai))
    let badge = TimeZoneHelper.dueBadgeText(effectiveISO: futureISO, todayYMD: "2026-12-17", in: shanghai)
    expectEqual(badge?.text, "9 天后到期", "Future due badge must read '9 天后到期'")
    expectEqual(badge?.overdueDays, 0, "Future due overdueDays must be 0")

    // P2-08 回归：00:00:00 全天任务显示「今天」而非午夜「00:00」，带具体时刻的任务显示 HH:mm
    let todayAllDayISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 0, minute: 0, in: shanghai))
    let todayTimedISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 14, minute: 30, in: shanghai))
    expectEqual(
        TimeZoneHelper.dueBadgeText(effectiveISO: todayAllDayISO, todayYMD: "2026-12-17", in: shanghai)?.text,
        "今天",
        "All-day 00:00 task displays '今天' instead of '00:00'"
    )
    expectEqual(
        TimeZoneHelper.dueBadgeText(effectiveISO: todayTimedISO, todayYMD: "2026-12-17", in: shanghai)?.text,
        "14:30",
        "Timed today task displays '14:30'"
    )

    let overdueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 14, hour: 9, minute: 0, in: shanghai))
    let overdueBadge = TimeZoneHelper.dueBadgeText(effectiveISO: overdueISO, todayYMD: "2026-12-17", in: shanghai)
    expectEqual(overdueBadge?.text, "逾期 3 天", "Overdue badge text")
    expectEqual(overdueBadge?.overdueDays, 3, "Overdue days count")
}

// MARK: - Suite 2: 二十四节气、农历缓存与法定调休

func runAlmanacAndHolidaySuite() {
    print("==> [2/7] Running Solar Almanac Cache & CN Holiday Suite...")
    let alm = SolarAlmanac.compute(for: "2026-12-17")
    let almCached = SolarAlmanac.compute(for: "2026-12-17")
    expectEqual(alm, almCached, "Almanac cache returns identical snapshot")
    expectEqual(alm?.currentTerm, "大雪", "2026-12-17 falls in 大雪")
    expectEqual(alm?.pentadOrder, "三候", "2026-12-17 is 大雪三候")
    expectEqual(alm?.nextTerm, "冬至", "Next solar term after 大雪 is 冬至")

    let dongzhi = SolarAlmanac.exactTermName(for: "2026-12-22") ?? SolarAlmanac.exactTermName(for: "2026-12-21")
    expectEqual(dongzhi, "冬至", "2026 冬至 exact day")

    expect(!CnHolidayCalendar.isWorkday("2026-10-01"), "2026-10-01 is National Day holiday")
    expect(CnHolidayCalendar.isWorkday("2026-10-10"), "2026-10-10 is makeup workday")
    expectEqual(CnHolidayCalendar.badge(for: "2026-10-10"), .makeup, "Makeup badge 班")
}

// MARK: - Suite 3: 循环推进引擎（月末锚点恢复 + 调休顺延）

func runRecurrenceSuite() {
    print("==> [3/7] Running Recurrence Engine Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let jan31 = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 1, day: 31, hour: 9, minute: 30, in: tz))
    let rule = RecurrenceEngine.withAnchor(RecurRule(freq: .monthly, interval: 1), dueISO: jan31)

    let febNext = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: jan31, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: febNext, in: tz), "2026-02-28", "Monthly 31st clamps to Feb 28")
    expectEqual(TimeZoneHelper.hm(of: febNext, in: tz), "09:30", "Preserves 09:30 wall clock")

    let marNext = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: febNext!, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: marNext, in: tz), "2026-03-31", "Monthly 31st restores to Mar 31 via anchor")

    let fri = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 18, hour: 9, minute: 0, in: tz))
    let workdayRule = RecurrenceEngine.withAnchor(
        RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday),
        dueISO: fri
    )
    let monNext = RecurrenceEngine.nextOccurrence(rule: workdayRule, seedISO: fri, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: monNext, in: tz), "2026-12-21", "cn_workday skips weekend to Monday")
}

// MARK: - Suite 4: 一句话自然语言实时分词解析器（含 P1-06 全部 6 项边界回归）

func runQuickCaptureSuite() {
    print("==> [4/7] Running QuickCapture NLP Parser Suite (incl. P1-06 boundaries)...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    // 2026-12-17 为周四
    let now = TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 10, minute: 0, in: tz)
    let lists = FruitKind.allCases.enumerated().map { idx, fk in
        TaskList(id: idx + 1, name: fk.defaultListName, kind: ListKind(rawValue: fk.rawValue)!, color: fk.defaultColorHex, sort_order: idx + 1)
    }
    let tags = [TaskTag(id: 10, name: "科研", color: "#C8362B")]

    let parsed = QuickCaptureParser.parse(
        raw: "明早9点半组会汇报 @糖葫芦 #科研 #实验 !! 45分钟",
        lists: lists,
        tags: tags,
        in: tz,
        now: now
    )
    expectEqual(parsed.title, "组会汇报", "Cleaned NLP title")
    expectEqual(parsed.fruitKind, .tanghulu, "Matched @糖葫芦 list")
    expectEqual(parsed.priority, 2, "Matched !! urgent priority")
    expectEqual(parsed.durationMin, 45, "Matched 45分钟 duration")
    expectEqual(parsed.matchedTagIds, [10], "Matched existing #科研 tag")
    expectEqual(parsed.newTagNames, ["实验"], "Detected new #实验 tag")
    expectEqual(TimeZoneHelper.ymd(of: parsed.planISO, in: tz), "2026-12-18", "Tomorrow date")
    expectEqual(TimeZoneHelper.hm(of: parsed.planISO, in: tz), "09:30", "09:30 wall clock")

    // P1-06 (1): 无前导空格的「周五截止」须识别为 dueISO 死线而非 planISO
    let deadlineNoSpace = QuickCaptureParser.parse(raw: "周五截止 终稿校对 !", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(deadlineNoSpace.title, "终稿校对", "Cleaned deadline title")
    expectEqual(deadlineNoSpace.priority, 1, "Single ! priority")
    expect(deadlineNoSpace.planISO == nil, "Deadline syntax must not set planISO")
    expectEqual(TimeZoneHelper.ymd(of: deadlineNoSpace.dueISO, in: tz), "2026-12-18", "Friday deadline dueISO")

    // P1-06 (2): 「今晚8点」须解析为 20:00 而非早上 08:00
    let tonight8 = QuickCaptureParser.parse(raw: "今晚8点整理实验记录", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(tonight8.title, "整理实验记录", "Tonight title")
    expectEqual(TimeZoneHelper.ymd(of: tonight8.planISO, in: tz), "2026-12-17", "Tonight YMD")
    expectEqual(TimeZoneHelper.hm(of: tonight8.planISO, in: tz), "20:00", "Tonight 8pm must be 20:00")

    // P1-06 (3): 「3200点」不得被误吞为 00:00 钟点
    let stockIndex = QuickCaptureParser.parse(raw: "关注上证3200点走势 30m", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(stockIndex.title, "关注上证3200点走势", "3200点 preserved intact in title")
    expect(stockIndex.planISO == nil && stockIndex.dueISO == nil, "3200点 does not trigger clock match")
    expectEqual(stockIndex.durationMin, 30, "30m duration parsed after clock pass")

    // P1-06 (4): 普通「工作日」vs「法定工作日」严格区分
    let normalWorkday = QuickCaptureParser.parse(raw: "工作日 早上9点晨会", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(normalWorkday.recur?.freq, .weekly, "普通工作日 maps to weekly")
    expectEqual(normalWorkday.recur?.byWeekday, [1, 2, 3, 4, 5], "普通工作日 Mon..Fri")
    expect(normalWorkday.recur?.calendarPolicy == nil, "普通工作日 has nil calendarPolicy")

    let cnWorkday = QuickCaptureParser.parse(raw: "法定工作日9点半写日报", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(cnWorkday.recur?.freq, .daily, "法定工作日 maps to daily")
    expectEqual(cnWorkday.recur?.calendarPolicy, .cn_workday, "法定工作日 sets cn_workday policy")

    // P1-06 (5): 「每周一三五」在周四创建时首次锚点自动对齐到最近命中日（周五 2026-12-18）
    let recurParsed = QuickCaptureParser.parse(
        raw: "每周一三五 晚上8点挥拍训练",
        lists: lists,
        tags: tags,
        in: tz,
        now: now
    )
    expectEqual(recurParsed.fruitKind, .tennis, "Recurring task auto-assigns to 网球 basket")
    expectEqual(recurParsed.recur?.byWeekday, [1, 3, 5], "Weekly Mon/Wed/Fri")
    expectEqual(TimeZoneHelper.ymd(of: recurParsed.dueISO, in: tz), "2026-12-18", "Aligned from Thu Dec 17 to Fri Dec 18")
    expectEqual(TimeZoneHelper.hm(of: recurParsed.dueISO, in: tz), "20:00", "20:00 evening training")

    // P1-06 (6): 完成后循环 + `~搁置` 与循环共存时自动归一为 active
    let completionMode = QuickCaptureParser.parse(raw: "完成后每3天给绿植浇水", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(completionMode.recur?.mode, .completion, "完成后每3天 sets mode=.completion")
    expectEqual(completionMode.recur?.interval, 3, "interval 3")

    let somedayWithRecur = QuickCaptureParser.parse(raw: "每天背单词 ~搁置", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(somedayWithRecur.bucket, .active, "Recurring task overrides ~搁置 to active")

    let pureSomeday = QuickCaptureParser.parse(raw: "读完《乡土中国》 ~搁置", lists: lists, tags: tags, in: tz, now: now)
    expectEqual(pureSomeday.bucket, .someday, "Pure ~搁置 task stays in someday bucket")
}

// MARK: - Suite 5: 单机 SQLite 仓储、防幽灵行、父子级联撤销与双向备份兼容

func runSQLiteRepositorySuite() throws {
    print("==> [5/7] Running Standalone SQLite, Zero-Ghost Uncomplete & Backup Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let tempFile = FileManager.default.temporaryDirectory
        .appendingPathComponent("gq_test_\(UUID().uuidString).sqlite")
    defer { try? FileManager.default.removeItem(at: tempFile) }

    let db = try SQLiteDatabase(path: tempFile.path)
    let repo = try LocalTaskRepository(db: db, seedStarterDataIfEmpty: false)
    let today = "2026-12-17"
    let now = TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 12, minute: 0, in: tz)

    let lists = try repo.fetchLists(todayYMD: today, in: tz)
    expectEqual(lists.count, 4, "Four default fruit lists seeded")

    let hawID = lists.first(where: { $0.kind == .tanghulu })!.id
    let tennisID = lists.first(where: { $0.kind == .tennis })!.id

    let parent = try repo.createTask(
        draft: TaskDraft(title: "发布桌面端 v1.0.1", list_id: hawID, priority: 2, tag_names: ["发布"]),
        in: tz
    )
    let child1 = try repo.createTask(
        draft: TaskDraft(title: "提前独立完成的子任务", list_id: hawID, parent_id: parent.id),
        in: tz
    )
    let child2 = try repo.createTask(
        draft: TaskDraft(title: "随父任务一起级联完成的子任务", list_id: hawID, parent_id: parent.id),
        in: tz
    )

    // 先独立完成 child1，稍后再完成 parent（级联完成 child2）
    _ = try repo.completeTask(id: child1.id, in: tz, now: now.addingTimeInterval(-120))
    _ = try repo.completeTask(id: parent.id, in: tz, now: now)
    let subsAllDone = try repo.fetchSubtasks(parentID: parent.id)
    expect(subsAllDone.allSatisfy { $0.status == .done }, "Cascaded subtask completion")

    // P0-04 & P1-09 回归：点击勾选框取消完成（completionRowID == nil）绝不残留幽灵副本，且精准还原同刻子任务、保留更早独立完成的子任务！
    _ = try repo.uncompleteTask(id: parent.id, restoreDueAt: nil, completionRowID: nil, in: tz)
    let todayAfterUncomplete = try repo.fetchTodayTasks(todayYMD: today, in: tz)
    expectEqual(
        todayAfterUncomplete.filter { $0.realTaskID == parent.id }.count,
        1,
        "Zero ghost duplicate rows after uncompleteTask(completionRowID: nil)"
    )
    expectEqual(todayAfterUncomplete.first(where: { $0.id == parent.id })?.status, .pending, "Parent restored to pending")
    let subsAfterParentUndo = try repo.fetchSubtasks(parentID: parent.id)
    expectEqual(subsAfterParentUndo.first(where: { $0.id == child1.id })?.status, .done, "Earlier independently completed child1 stays done")
    expectEqual(subsAfterParentUndo.first(where: { $0.id == child2.id })?.status, .pending, "Cascade-completed child2 reverts to pending")

    // P0-04 回归：循环任务当日打卡生成带 backingTaskID/completionLogID 的合成行，通过合成行取消打卡可精准回拨且 0 幽灵行
    let todayMorning = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 8, minute: 30, in: tz))
    let todayRemind = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 8, minute: 0, in: tz))
    let recurTask = try repo.createTask(
        draft: TaskDraft(
            title: "每日挥拍打卡",
            list_id: tennisID,
            due_at: todayMorning,
            plan_at: todayMorning,
            reminder_at: todayRemind,
            recur: RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: todayMorning)
        ),
        in: tz
    )
    _ = try repo.completeTask(id: recurTask.id, in: tz, now: now)
    let advancedRecur = try repo.fetchTask(byID: recurTask.id)!
    expectEqual(TimeZoneHelper.ymd(of: advancedRecur.due_at, in: tz), "2026-12-18", "Recurring due_at advanced to tomorrow")
    expectEqual(TimeZoneHelper.ymd(of: advancedRecur.plan_at, in: tz), "2026-12-18", "Recurring plan_at also advanced to tomorrow")
    expectEqual(TimeZoneHelper.ymd(of: advancedRecur.reminder_at, in: tz), "2026-12-18", "Recurring reminder_at shifted to tomorrow")

    let todayWithRecurLog = try repo.fetchTodayTasks(todayYMD: today, in: tz)
    let syntheticRow = todayWithRecurLog.first(where: { $0.isSyntheticCompletionRow && $0.realTaskID == recurTask.id })
    expect(syntheticRow != nil, "Synthetic completion row projected for today's recurring check-in")

    // 通过合成行的 realTaskID + completionLogID 撤销打卡
    _ = try repo.uncompleteTask(
        id: syntheticRow!.realTaskID,
        restoreDueAt: syntheticRow!.due_at,
        completionRowID: syntheticRow!.completionLogID,
        in: tz
    )
    let rolledBackRecur = try repo.fetchTask(byID: recurTask.id)!
    expectEqual(TimeZoneHelper.ymd(of: rolledBackRecur.due_at, in: tz), "2026-12-17", "Recurring due_at rolled back to today")
    let todayAfterRecurUndo = try repo.fetchTodayTasks(todayYMD: today, in: tz)
    expect(todayAfterRecurUndo.filter(\.isSyntheticCompletionRow).isEmpty, "Synthetic row removed cleanly after undo")

    // 软删已完成任务后，其 completions 不再混入今日或月历统计
    _ = try repo.completeTask(id: parent.id, in: tz, now: now)
    _ = try repo.softDeleteTask(id: child1.id)
    Thread.sleep(forTimeInterval: 0.01)
    let parentStamp = try repo.softDeleteTask(id: parent.id)
    let todayAfterSoftDel = try repo.fetchTodayTasks(todayYMD: today, in: tz)
    expect(todayAfterSoftDel.allSatisfy { $0.realTaskID != parent.id }, "Soft-deleted task leaves zero ghost completion rows")

    try repo.restoreSoftDeletedTask(id: parent.id, deletedStamp: parentStamp)
    expectEqual((try repo.fetchSubtasks(parentID: parent.id)).count, 1, "Earlier separately deleted child1 remains deleted")

    // P0-02 回归：快照导出与导入完整保留 `completions` 完成历史！
    let snap = try repo.exportSnapshot(timezone: tz.identifier)
    expect(!snap.completions.isEmpty, "Exported snapshot includes completions")
    let db2 = try SQLiteDatabase(path: ":memory:")
    let repo2 = try LocalTaskRepository(db: db2, seedStarterDataIfEmpty: false)
    try repo2.importSnapshot(snap)
    let snap2 = try repo2.exportSnapshot(timezone: tz.identifier)
    expectEqual(snap2.tasks.count, snap.tasks.count, "Snapshot round-trip preserves tasks")
    expectEqual(snap2.completions.count, snap.completions.count, "Snapshot round-trip preserves completions history")

    // P3-01 回归：兼容导入服务端 `guoqian-backup-v1` JSON 格式
    let serverBackupJSON = """
    {
      "schema": "guoqian-backup-v1",
      "data": {
        "lists": [{"id": 1, "name": "糖葫芦", "kind": "tanghulu", "color": "#C8362B", "sort_order": 1}],
        "tags": [{"id": 5, "name": "审计", "color": "#C23A2E"}],
        "tasks": [{"id": 42, "list_id": 1, "title": "来自服务端备份的果签", "notes": "手札完好", "priority": 1, "bucket": "active", "status": "done", "completed_at": "2026-12-17T04:00:00.000Z", "sort_order": 1}],
        "task_tags": [{"task_id": 42, "tag_id": 5}],
        "completions": [{"id": 9, "task_id": 42, "completed_at": "2026-12-17T04:00:00.000Z", "due_at": null}]
      }
    }
    """.data(using: .utf8)!
    let db3 = try SQLiteDatabase(path: ":memory:")
    let repo3 = try LocalTaskRepository(db: db3, seedStarterDataIfEmpty: false)
    let importedCounts = try repo3.importFlexibleJSONData(serverBackupJSON)
    expectEqual(importedCounts.taskCount, 1, "Imported 1 task from guoqian-backup-v1")
    expectEqual(importedCounts.completionCount, 1, "Imported 1 completion from guoqian-backup-v1")
    expectEqual((try repo3.fetchTask(byID: 42))?.tags.first?.name, "审计", "Reconstructed task_tags from server backup")
}

// MARK: - Suite 6: Outbox 主键晋升外键级联（P0-05）、永久错误隔离（P0-06）与远端循环基线保护（P1-02）

@MainActor
func runOutboxAndWorkspaceCoordinatorSuite() throws {
    print("==> [6/7] Running Outbox PK Promotion, Permanent Error Isolation & Store Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let db = try SQLiteDatabase(path: ":memory:")
    let repo = try LocalTaskRepository(db: db, seedStarterDataIfEmpty: false)

    // P0-05 回归：联机新建带 `#标签` + 子任务的负数临时 ID 任务，晋升为服务端正整数 ID 时 `task_tags` 与子任务零外键冲突且无双份残留
    let negParent = try repo.createTask(
        draft: TaskDraft(title: "带标签的离线新建父签", tag_names: ["外键测试", "v1.0.1"]),
        in: tz,
        useNegativeTempID: true,
        clientTempID: "tmp_pk_parent"
    )
    expect(negParent.id < 0, "Created with negative temporary ID")
    let negChild = try repo.createTask(
        draft: TaskDraft(title: "离线子任务", parent_id: negParent.id),
        in: tz,
        useNegativeTempID: true,
        clientTempID: "tmp_pk_child"
    )
    try repo.enqueueMutation(MutationItem(mutation_id: "mut_p", op: .taskCreate, temp_id: "tmp_pk_parent", payload: ["title": .string(negParent.title)]))

    let negMap = try repo.completeOutboxPush(
        succeededMutationIDs: ["mut_p"],
        idMap: ["tmp_pk_parent": 501],
        failuresByMutationID: [:]
    )
    expectEqual(negMap[negParent.id], 501, "Returned negID -> serverID 501 mapping")
    try expect((try repo.fetchTask(byID: negParent.id)) == nil, "Old negative ID removed cleanly (no duplicate!)")
    let promoted = try repo.fetchTask(byID: 501)
    expect(promoted != nil, "Promoted task #501 exists")
    expectEqual(promoted?.tags.count, 2, "Both tags migrated to promoted task #501 without FK failure")
    expectEqual((try repo.fetchTask(byID: negChild.id))?.parent_id, 501, "Child parent_id updated to 501")

    // P0-06 回归：`task.create` 遇到 404/400/424 永久错误绝不误删，进入 `is_permanent_error = 1` 隔离池，且可一键改存收集箱重试
    try repo.enqueueMutation(MutationItem(
        mutation_id: "mut_bad_404",
        op: .taskCreate,
        temp_id: "tmp_orphan",
        payload: ["title": .string("清单被删的离线任务"), "list_id": .int(9999), "parent_id": .int(8888)]
    ))
    _ = try repo.completeOutboxPush(
        succeededMutationIDs: [],
        idMap: [:],
        failuresByMutationID: ["mut_bad_404": (status: 404, message: "清单不存在")]
    )
    expectEqual((try repo.loadOutbox(includePermanentErrors: false)).count, 0, "Permanent 404 excluded from active 15s retry loop")
    let permPool = try repo.loadPermanentErrorOutbox()
    expectEqual(permPool.count, 1, "404 task.create preserved in permanent error pool (zero data loss!)")
    expectEqual(permPool.first?.lastError, "清单不存在", "Error reason recorded")

    try repo.retryPermanentErrorsInInbox()
    expectEqual((try repo.loadPermanentErrorOutbox()).count, 0, "Cleared from permanent error pool after inbox rescue")
    let rescued = try repo.loadOutbox(includePermanentErrors: false)
    expectEqual(rescued.count, 1, "Re-queued into active outbox")
    expect(rescued.first?.item.mutation_id != "mut_bad_404", "Assigned fresh mutation_id to bypass idempotency cache")
    expect(rescued.first?.item.payload?["list_id"] == nil && rescued.first?.item.payload?["parent_id"] == nil, "Stripped invalid list_id & parent_id")

    // P1-02 回归：`replaceRemoteBaseline` 接收今日已打卡循环日志时保留 `pending` 循环母任务不被覆写为永久 `done`
    let tennisList = TaskList(id: 2, name: "网球", kind: .tennis, color: "#9FB222", sort_order: 2)
    let pendingMother = TaskItem(
        id: 77,
        list_id: 2,
        title: "每日晨跑",
        due_at: "2026-12-18T00:00:00.000Z",
        recur: RecurRule(freq: .daily, interval: 1),
        status: .pending,
        list: tennisList
    )
    let todayCheckinLog = CompletionLogItem(
        id: 0,
        task_id: 77,
        task_title: "每日晨跑",
        list_kind: .tennis,
        completed_at: "2026-12-17T01:00:00.000Z",
        previous_due_at: "2026-12-17T00:00:00.000Z"
    )
    try repo.replaceRemoteBaseline(
        lists: [tennisList],
        tags: [],
        tasks: [pendingMother],
        todayRecurringCompletions: [todayCheckinLog]
    )
    expectEqual((try repo.fetchTask(byID: 77))?.status, .pending, "Mother recurring task #77 stays pending for tomorrow")
    let todayProjected = try repo.fetchTodayTasks(todayYMD: "2026-12-17", in: tz)
    expect(todayProjected.contains(where: { $0.realTaskID == 77 && $0.status == .done }), "Today view still shows today's completed check-in")

    // P1-09 & P2-02 回归：WorkspaceCoordinator 果袋同源计数与底部橡皮擦无损收纳（保留统计）
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq_ws_test_\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteDefaults = UserDefaults(suiteName: "com.ccccmd.guoqiandesk.test.\(UUID().uuidString)")!
    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "1.0.1")

    let basketSum = FruitKind.allCases.reduce(0) { $0 + (store.selectedDayPendingByFruit[$1] ?? 0) }
    expectEqual(store.selectedDayTotalPendingCount, basketSum, "全部 count strictly equals sum of 4 fruit baskets on starter data")

    if let firstTask = store.todayTasks.first(where: { $0.status == .pending }) {
        store.toggleComplete(firstTask)
    }
    let doneInTodayBeforeSweep = store.todayTasks.filter { $0.status == .done }.count
    expect(doneInTodayBeforeSweep >= 1, "At least 1 task completed today")

    store.sweepCompletedTodayWithEraser()
    expectEqual(store.foldedCompletedCountForSelectedDay, doneInTodayBeforeSweep, "Completed row folded by summary eraser")
    expect(store.filteredTasksForDisplay.filter { $0.status == .done }.isEmpty, "Folded completed rows hidden from display list")
    expectEqual(store.todayTasks.filter { $0.status == .done }.count, doneInTodayBeforeSweep, "ProgressSkewer todayTasks done count preserved!")
    expectEqual(store.monthSummaries[store.todayYMD]?.doneCount, doneInTodayBeforeSweep, "Month calendar ✓N doneCount preserved!")

    if let undoTicket = store.undoStack.first {
        store.performUndo(undoTicket)
        expectEqual(store.foldedCompletedCountForSelectedDay, 0, "Undo ticket restores folded completed rows")
    }
}

// MARK: - Suite 7: 离线 Outbox `temp_id` 级联重写与语义化版本比较

func runSyncProtocolAndSemverSuite() throws {
    print("==> [7/7] Running Offline Outbox temp_id Rewrite & Semver Suite...")
    let childCreate = MutationItem(
        mutation_id: "m2",
        op: .taskCreate,
        temp_id: "tmp_child",
        payload: ["title": .string("子任务"), "parent_id": .string("tmp_parent")]
    )
    let childComplete = MutationItem(
        mutation_id: "m3",
        op: .taskComplete,
        target_id: .temp("tmp_child")
    )
    let rewrittenCreate = childCreate.rewritten(with: ["tmp_parent": 108])
    expectEqual(rewrittenCreate.payload?["parent_id"], .int(108), "parent_id temp string rewritten to server Int 108")

    let rewrittenComplete = childComplete.rewritten(with: ["tmp_child": 109])
    expectEqual(rewrittenComplete.target_id, .id(109), "target_id temp string rewritten to server Int 109")

    expect(GitHubReleaseChecker.compareSemver("2.1.0", isNewerThan: "2.0.0"), "2.1.0 > 2.0.0")
    expect(GitHubReleaseChecker.compareSemver("1.1.0", isNewerThan: "1.0.1"), "1.1.0 > 1.0.1")
    expect(GitHubReleaseChecker.compareSemver("1.0.1", isNewerThan: "1.0.0"), "1.0.1 > 1.0.0")
    expect(!GitHubReleaseChecker.compareSemver("1.0.1", isNewerThan: "1.0.1"), "1.0.1 == 1.0.1")
    expect(GuoQianAPIClient.isPrivateNetworkHost("192.168.3.202"), "LAN IP recognized")
    expect(GuoQianAPIClient.isPrivateNetworkHost("100.88.1.5"), "Tailscale IP recognized")
    expect(!GuoQianAPIClient.isPrivateNetworkHost("todo.example.com"), "Public host requires HTTPS")
}

// MARK: - Suite 8: v2.1.0 节气藏印匣、钟摆入历/15m 辰光磁吸撤销、清酸台、燃香浮囊记忆与寻签令检索

@MainActor
func runVisualImpactV21Suite() throws {
    print("==> [8/8] Running v2.1.0 Seasonal Seals, Timeline 15m Snap, Triage Deck, FocusPill & Search Suite...")

    // 1. 二十四节气藏印匣推演：跨年冬至（12-25 与 01-02）合并钤印 + 阴阳印交替 + 四季大气微粒映射
    let seals = SeasonalSealEngine.computeSeals(from: [
        .init(dayYMD: "2026-04-06", count: 2, sampleTitle: "清明踏青整理"),
        .init(dayYMD: "2026-12-25", count: 3, sampleTitle: "冬至岁末收官"),
        .init(dayYMD: "2027-01-02", count: 4, sampleTitle: "跨年冬至续章")
    ])
    expectEqual(seals.count, 24, "24 solar terms generated")
    expectEqual(seals[0].isIntaglio, true, "Even index 0 uses intaglio (阴文满朱)")
    expectEqual(seals[1].isIntaglio, false, "Odd index 1 uses relief (阳文朱框)")
    let qingming = seals.first(where: { $0.name == "清明" })!
    expect(qingming.unlocked, "清明 unlocked")
    expectEqual(qingming.count, 2, "清明 count 2")
    expectEqual(qingming.firstDay, "2026-04-06", "清明 firstDay")
    let dongzhi = seals.first(where: { $0.name == "冬至" })!
    expect(dongzhi.unlocked, "Cross-year 冬至 unlocked")
    expectEqual(dongzhi.count, 7, "Cross-year 冬至 sums Dec 25 (3) + Jan 02 (4) = 7")
    expectEqual(dongzhi.firstDay, "2026-12-25", "Earliest 冬至 stamp day recorded")

    expectEqual(SeasonalSealEngine.particleKind(forTermName: "清明"), .springPetalRain, "Spring term -> springPetalRain")
    expectEqual(SeasonalSealEngine.particleKind(forTermName: "夏至"), .summerSunMote, "Summer term -> summerSunMote")
    expectEqual(SeasonalSealEngine.particleKind(forTermName: "秋分"), .autumnGinkgo, "Autumn term -> autumnGinkgo")
    expectEqual(SeasonalSealEngine.particleKind(forTermName: "大雪"), .winterSnow, "Winter term -> winterSnow")

    // 2. WorkspaceCoordinator 空间交互状态机：钟摆拖拽排期 + 15m 辰光磁吸 + 一键无损撤销 + 循环任务拒拖保护
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq_v21_test_\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteDefaults = UserDefaults(suiteName: "com.ccccmd.guoqiandesk.v21.\(UUID().uuidString)")!
    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.1.0")
    let tz = store.activeTimeZone

    // 循环任务禁止拖拽改期（AGENTS.md 铁律：防止破坏循环锚点）
    if let recurTask = store.todayTasks.first(where: { $0.recur != nil }) {
        let scheduledRecur = store.scheduleTaskOnDate(recurTask, targetYMD: TimeZoneHelper.shiftYMD(store.todayYMD, days: 2))
        expectEqual(scheduledRecur, false, "Recurring task strictly rejects drag-scheduling")
    }

    // 普通待办钟摆拖入后天 + 14:08 自动 15m 磁吸为 14:15 + Undo 完整恢复原时间戳
    let normalTask = store.todayTasks.first(where: { $0.status == .pending && $0.recur == nil })!
    let origPlan = normalTask.plan_at
    let origDue = normalTask.due_at
    let dayAfterTomorrow = TimeZoneHelper.shiftYMD(store.todayYMD, days: 2)
    expectEqual(store.scheduleTaskOnDate(normalTask, targetYMD: dayAfterTomorrow), true, "Drag-scheduled onto target date")
    store.selectDay(dayAfterTomorrow)
    let movedOnDay = store.selectedDayTasks.first(where: { $0.realTaskID == normalTask.realTaskID })
    expect(movedOnDay != nil, "Task appears on target date after drag-schedule")

    if let undoDrag = store.undoStack.first {
        store.performUndo(undoDrag)
        store.selectDay(store.todayYMD)
        let restored = store.todayTasks.first(where: { $0.realTaskID == normalTask.realTaskID })
        expectEqual(restored?.plan_at, origPlan, "Undo drag-schedule restores exact original plan_at")
        expectEqual(restored?.due_at, origDue, "Undo drag-schedule restores exact original due_at")
    }

    let latestNormal = store.todayTasks.first(where: { $0.realTaskID == normalTask.realTaskID })!
    expectEqual(store.scheduleTaskAtClock(latestNormal, dayYMD: store.todayYMD, hour: 14, quarterMinute: 8), true, "Scheduled on 12-Shichen timeline")
    let timedTask = store.todayTasks.first(where: { $0.realTaskID == normalTask.realTaskID })!
    expectEqual(TimeZoneHelper.hm(of: timedTask.effectiveISO, in: tz), "14:15", "14:08 snaps cleanly to nearest 15m grid 14:15")

    // 3. 逾期柠檬「清酸台」扑克分拣与「积压 N 天的酸，挤掉了」回执文案
    let fiveDaysAgoYMD = TimeZoneHelper.shiftYMD(store.todayYMD, days: -5)
    let (oy, om, od) = TimeZoneHelper.parseYMD(fiveDaysAgoYMD)!
    let overdueFiveISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: oy, month: om, day: od, hour: 10, minute: 0, in: tz))
    let lemonListID = store.lists.first(where: { $0.kind == .tanghulu })?.id
    let acidTask = store.createTask(
        draft: TaskDraft(title: "积压五天的实验图表精修", notes: "补充显著性检验误差棒", list_id: lemonListID, due_at: overdueFiveISO, tag_names: ["论文图表"])
    )!
    expect(store.overdueTriageQueue.contains(where: { $0.realTaskID == acidTask.id }), "5-day overdue non-recurring task enters OverdueTriageQueue")

    // 「寻签令」全文检索匹配标题、手札备注与 #标签
    expect(store.searchTasks(query: "误差棒").contains(where: { $0.realTaskID == acidTask.id }), "Command search matches task notes")
    expect(store.searchTasks(query: "论文图表").contains(where: { $0.realTaskID == acidTask.id }), "Command search matches #tag name")

    // 清酸台移入「择日再议」并支持撤销
    let triageItem = store.overdueTriageQueue.first(where: { $0.realTaskID == acidTask.id })!
    store.applyTriageDecision(triageItem, decision: .moveToSomeday)
    expect(!store.overdueTriageQueue.contains(where: { $0.realTaskID == acidTask.id }), "Moved to Someday leaves OverdueTriageQueue")
    if let undoSomeday = store.undoStack.first {
        store.performUndo(undoSomeday)
    }
    expect(store.overdueTriageQueue.contains(where: { $0.realTaskID == acidTask.id }), "Undo restores task back to OverdueTriageQueue")

    // 直接划销积压 >=3 天任务触发「积压 N 天的酸，挤掉了」柠檬专属回执
    let restoredAcid = store.overdueTriageQueue.first(where: { $0.realTaskID == acidTask.id })!
    store.toggleComplete(restoredAcid)
    expect(store.undoStack.first?.message.contains("已完成逾期") == true, "Completing >=3d overdue task emits clear overdue completion message")

    // 4. Stage 3 迷你燃香灵动浮囊阶位记忆与解锁自动退囊
    store.desktopStage = .expanded
    store.toggleFocusZipper(locked: true, taskTitle: "宋式焚香专注测试")
    store.enterFocusPill()
    expectEqual(store.desktopStage, .focusPill, "Entered Stage 3 FocusPill")
    store.exitFocusPill()
    expectEqual(store.desktopStage, .expanded, "ExitFocusPill restores Expanded stage")
    store.enterFocusPill()
    store.toggleFocusZipper(locked: false)
    expectEqual(store.desktopStage, .expanded, "Unlocking focus automatically exits FocusPill back to Expanded")

    // 5. 昼夜圆形扩散帷幕状态流转
    store.switchThemeWithCurtain(.emberNight, originNormX: 0.72, originNormY: 0.08)
    expectEqual(store.themeStyle, .emberNight, "Circular curtain switched theme to EmberNight")
    expect(store.activeThemeReveal != nil, "ThemeRevealTransition snapshot emitted")
}

// MARK: - Optional Live E2E Suite against GuoQian Fastify Server

func runLiveServerE2ESuite(baseURL: String) async throws {
    print("==> [E2E] Running Live Sync, Notes/Restore, Recurring Baseline & Incremental Subtask Merge against \(baseURL)...")
    let api = GuoQianAPIClient()
    let origin = try GuoQianAPIClient.normalizeOrigin(baseURL, allowPrivateHTTP: true)

    let (health, ms) = try await api.checkHealth(origin: origin)
    expect(health.ok, "Server /api/v1/health ok (\(ms)ms)")

    let uname = "desk_e2e_\(Int.random(in: 10000...99999))"
    let auth = try await api.register(origin: origin, username: uname, password: "desk_password_2026")
    let session = AuthSession(origin: origin, token: auth.token, user: auth.user, allowPrivateHTTP: true)

    // 1. 准备含父子任务、标签、自建清单的本地单机库，验证首次合并 + 已存在父任务下二次新增子任务（P1-04）！
    let tz = TimeZoneHelper.resolve(auth.user.timezone)
    let todayYMD = TimeZoneHelper.todayKey(in: tz)
    let standaloneDB = try SQLiteDatabase(path: ":memory:")
    let standaloneRepo = try LocalTaskRepository(db: standaloneDB, seedStarterDataIfEmpty: false)
    let localLists = try standaloneRepo.fetchLists(todayYMD: todayYMD, in: tz)
    let hawLocalID = localLists.first(where: { $0.kind == .tanghulu })!.id
    let customLocal = try standaloneRepo.createCustomList(name: "桌面灵感箱", color: "#C8362B")

    let pTask = try standaloneRepo.createTask(
        draft: TaskDraft(title: "单机积攒的项目串", list_id: hawLocalID, priority: 2, tag_names: ["桌面端"]),
        in: tz
    )
    _ = try standaloneRepo.createTask(
        draft: TaskDraft(title: "单机子任务山楂果一", list_id: hawLocalID, parent_id: pTask.id),
        in: tz
    )
    _ = try standaloneRepo.createTask(
        draft: TaskDraft(title: "自建清单里的待办", list_id: customLocal.id),
        in: tz
    )

    let report1 = try await CloudMergeService.mergeStandaloneIntoCloud(
        standaloneRepo: standaloneRepo,
        apiClient: api,
        session: session
    )
    expectEqual(report1.createdLists, 1, "Created 1 custom list on server")
    expectEqual(report1.pushedTasks, 3, "Pushed 3 tasks (parent + child1 + custom) to server")
    expectEqual(report1.failedCount, 0, "Zero failed mutations in report1")

    // P1-04 关键验证：在单机已合并的父任务下再新增第 2 颗子任务，二次合并须准确挂入远端同一父任务而非变成顶层孤儿！
    _ = try standaloneRepo.createTask(
        draft: TaskDraft(title: "二次新增的子任务山楂果二", list_id: hawLocalID, parent_id: pTask.id),
        in: tz
    )
    let report2 = try await CloudMergeService.mergeStandaloneIntoCloud(
        standaloneRepo: standaloneRepo,
        apiClient: api,
        session: session
    )
    expectEqual(report2.pushedTasks, 1, "Second merge pushes only the 1 new child task")
    let baselineAfterMerge2 = try await api.fetchBaseline(session: session)
    let remoteParent = baselineAfterMerge2.tasks.first(where: { $0.title == "单机积攒的项目串" && $0.parent_id == nil })
    expect(remoteParent != nil, "Remote parent found in baseline")
    expectEqual(remoteParent?.subtasks.total, 2, "New child2 attached under existing remote parent (subtasks.total == 2)!")

    // 2. P1-03 & P2-08 验证：手札备注 `PATCH /tasks/:id`、软删与 `POST /tasks/:id/restore`、`focus.create` 专注记录上云
    if let rp = remoteParent {
        let patched = try await api.patchTaskNotes(session: session, taskID: rp.id, notes: "跨端同步的手札备注内容")
        expectEqual(patched.notes, "跨端同步的手札备注内容", "PATCH /api/v1/tasks/:id persisted notes")

        let delPush = try await api.syncPush(
            session: session,
            mutations: [MutationItem(op: .taskDelete, target_id: .id(rp.id))]
        )
        expectEqual(delPush.results.first?.ok, true, "Soft-deleted remote parent via syncPush")

        let restored = try await api.restoreTask(session: session, taskID: rp.id)
        expectEqual(restored.id, rp.id, "POST /api/v1/tasks/:id/restore restored soft-deleted parent from trash")
    }

    // 3. P1-02 实机验证：远端今日已打卡的循环任务，`fetchBaseline` 绝不把母任务覆写为 `done`！
    let (ty, tm, td) = TimeZoneHelper.parseYMD(todayYMD)!
    let todayDueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 0, in: tz))
    let recurPush = try await api.syncPush(
        session: session,
        mutations: [
            MutationItem(
                mutation_id: "e2e_recur_create_\(UUID().uuidString)",
                op: .taskCreate,
                temp_id: "tmp_e2e_recur",
                payload: [
                    "title": .string("E2E每日循环测试"),
                    "due_at": .string(todayDueISO),
                    "recur": .object(["freq": .string("daily"), "interval": .int(1)])
                ]
            ),
            MutationItem(
                mutation_id: "e2e_recur_done_\(UUID().uuidString)",
                op: .taskComplete,
                target_id: .temp("tmp_e2e_recur"),
                payload: ["occurrence": .string(todayDueISO)]
            ),
            MutationItem(
                mutation_id: "e2e_focus_\(UUID().uuidString)",
                op: .focusCreate,
                payload: [
                    "duration_min": .int(25),
                    "task_title": .string("E2E番茄封签专注"),
                    "completed_on": .string(todayYMD)
                ]
            )
        ]
    )
    expectEqual(recurPush.results.filter(\.ok).count, 3, "Recurring create + complete + focus.create all succeeded on server")
    let recurServerID = recurPush.id_map["tmp_e2e_recur"]!

    let baselineWithRecur = try await api.fetchBaseline(session: session)
    let motherInBaseline = baselineWithRecur.tasks.first(where: { $0.id == recurServerID })
    expectEqual(motherInBaseline?.status, .pending, "P1-02 verified: recurring mother task remains pending in fetchBaseline!")
    expect(
        baselineWithRecur.todayRecurringCompletions.contains(where: { $0.task_id == recurServerID }),
        "P1-02 verified: today's recurring check-in captured separately in todayRecurringCompletions"
    )
}

// MARK: - Suite 9: v2.2.0「灵犀理签」对标时光序全闭环测试（NL批量生签/提醒词法/倒数日/四象限/ICS解析/双车道布局/朝夕复盘）

@MainActor
func runShiGuangXuParityV22Suite() throws {
    print("==> [9/9] Running v2.2.0 ShiGuangXu Parity Suite (NL Batch, Reminders, Countdowns, Matrix, ICS & Daily Review)...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let baseNow = TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 10, minute: 0, in: tz)

    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v22-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteDefaults = UserDefaults(suiteName: "gq.test.v22.\(UUID().uuidString)")!
    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.2.0")

    // 1. 自然语言多句切分、跨句上下文日期继承（"明天" -> 下午/晚上自动归入明日）、内联/缩进子任务与提醒偏移计算
    let multiParagraph = """
    明天上午9点半组会汇报（梳理核心结论大纲、汇总实验对比图表） 提前15分钟提醒 #科研 !!；下午3点评审第三章初稿 45m，晚上8点有氧慢跑30分钟
      - 准备跑鞋与心率带
    """
    let batchDrafts = NaturalLanguageBatchEngine.parseBatch(
        rawText: multiParagraph,
        lists: store.lists,
        tags: store.tags,
        in: tz,
        now: baseNow
    )
    expectEqual(batchDrafts.count, 3, "Multi-clause paragraph splits into 3 top-level ProposedTaskDraft items")
    expectEqual(TimeZoneHelper.ymd(of: batchDrafts[0].planISO, in: tz), "2026-12-18", "Clause 1 scheduled on tomorrow 2026-12-18")
    expectEqual(TimeZoneHelper.hm(of: batchDrafts[0].planISO, in: tz), "09:30", "Clause 1 clock is 09:30")
    expectEqual(batchDrafts[0].remindOffsetMin, 15, "Clause 1 extracted remindOffsetMin = 15")
    expectEqual(TimeZoneHelper.hm(of: batchDrafts[0].reminderISO, in: tz), "09:15", "Clause 1 reminderISO calculated at 09:15")
    expectEqual(batchDrafts[0].subtasks.count, 2, "Clause 1 extracted 2 inline parenthetical subtasks")
    expectEqual(TimeZoneHelper.ymd(of: batchDrafts[1].planISO, in: tz), "2026-12-18", "Clause 2 inherits '明天' date context")
    expectEqual(TimeZoneHelper.hm(of: batchDrafts[1].planISO, in: tz), "15:00", "Clause 2 clock is 15:00")
    expectEqual(batchDrafts[1].durationMin, 45, "Clause 2 durationMin is 45 without colliding with reminder")
    expectEqual(TimeZoneHelper.ymd(of: batchDrafts[2].planISO, in: tz), "2026-12-18", "Clause 3 inherits '明天' date context")
    expectEqual(batchDrafts[2].subtasks, ["准备跑鞋与心率带"], "Indented bullet attached to Clause 3")

    // 相对倒计时提醒词法："20分钟后提醒我喝温水"
    let relParsed = QuickCaptureParser.parse(raw: "20分钟后提醒我喝温水", lists: store.lists, tags: store.tags, in: tz, now: baseNow)
    expectEqual(relParsed.title, "喝温水", "Relative reminder stripped cleanly leaving clean title")
    expectEqual(TimeZoneHelper.hm(of: relParsed.reminderISO, in: tz), "10:20", "20m relative reminder set to 10:20")

    // 2. LLM 推理标签剥离、JSON 提炼与密钥脱敏防御
    let noisyLLM = """
    <think>先分析用户的答辩准备节奏...</think>
    ```json
    {"tasks":[{"title":"整理答辩核心PPT","plan_at":"2026-12-20","plan_hm":"14:00","remind_offset_min":30,"duration_min":60,"priority":2,"tags":["答辩"],"list_hint":"tanghulu","subtasks":["导出高分消融图","编写逐页讲稿"]}]}
    ```
    """
    let decodedLLM = AiAssistantClient.decodeLLMTasksJSON(noisyLLM, lists: store.lists, in: tz)
    expectEqual(decodedLLM?.count, 1, "decodeLLMTasksJSON strips <think> and ```json fences")
    expectEqual(decodedLLM?.first?.fruitKind, .tanghulu, "LLM list_hint mapped to .tanghulu")
    expectEqual(TimeZoneHelper.hm(of: decodedLLM?.first?.reminderISO, in: tz), "13:30", "LLM remind_offset_min 30 -> 13:30")
    let redacted = AiAssistantClient.redactSecrets("Error 401 with key sk-proj-AbCdEf1234567890 and Bearer mySuperSecretToken999", secret: "mySuperSecretToken999")
    expect(!redacted.contains("AbCdEf1234567890") && !redacted.contains("mySuperSecretToken999"), "API keys redacted from error output")

    // 3. 批量拟签入库与一键整批撤销
    let beforeTotal = store.selectedDayTasks.count
    let createdCount = store.commitProposedBatch([
        ProposedTaskDraft(
            selected: true,
            title: "灵犀批量父任务",
            fruitKind: .tanghulu,
            planISO: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 11, minute: 0, in: tz)),
            durationMin: 45,
            priority: 2,
            subtasks: ["灵犀子步骤A", "灵犀子步骤B"]
        )
    ])
    expectEqual(createdCount, 3, "commitProposedBatch creates 1 parent + 2 child tasks")
    let insertedParent = store.selectedDayTasks.first(where: { $0.title == "灵犀批量父任务" })
    expect(insertedParent != nil, "Batch parent visible in selectedDayTasks")
    if let topTicket = store.undoStack.first {
        store.performUndo(topTicket)
    }
    expectEqual(store.selectedDayTasks.count, beforeTotal, "Whole-batch Undo removes parent and all generated subtasks atomically")

    // 4. 准点提醒去重投递与 Snooze 稍后提醒重武装
    var firedIDs: [Int] = []
    store.onReminderFired = { firedIDs.append($0.realTaskID) }
    let dueRemISO = TimeZoneHelper.formatISO(baseNow.addingTimeInterval(-30))
    let remTask = store.createTask(draft: TaskDraft(
        title: "准点提醒测试签",
        plan_at: dueRemISO,
        reminder_at: dueRemISO
    ))!
    store.checkDueRemindersNow(now: baseNow)
    expect(firedIDs.contains(remTask.realTaskID), "Due reminder fires callback")
    let fireCount1 = firedIDs.count
    store.checkDueRemindersNow(now: baseNow.addingTimeInterval(10))
    expectEqual(firedIDs.count, fireCount1, "Delivered reminder does not duplicate-fire for same reminder_at")
    store.snoozeReminder(remTask, minutes: 10, now: baseNow)
    store.checkDueRemindersNow(now: baseNow.addingTimeInterval(11 * 60))
    expectEqual(firedIDs.count, fireCount1 + 1, "Snoozed +10m reminder re-arms and fires at +11m")

    // 5. 吉日倒数签（未来倒数、过往正数纪念、每年循环跨年滚算）与 v3 备份往返
    let futureCD = store.saveCountdown(title: "论文截稿", targetYMD: "2027-01-04", recurrence: .none, fruitKind: .tanghulu)!
    expectEqual(futureCD.daysDelta(from: "2026-12-17"), 18, "Countdown future daysDelta == +18")
    let pastCD = store.saveCountdown(title: "立项纪念日", targetYMD: "2025-12-17", recurrence: .none, fruitKind: .bread)!
    expectEqual(pastCD.daysDelta(from: "2026-12-17"), -365, "Anniversary past daysDelta == -365")
    let yearlyBirthday = store.saveCountdown(title: "生日", targetYMD: "2000-02-29", recurrence: .yearly, fruitKind: .lemon)!
    expectEqual(yearlyBirthday.resolvedTargetYMD(from: "2026-12-17"), "2027-02-28", "Yearly Feb-29 birthday rolls to 2027-02-28 in non-leap year")

    // 6. RFC 5545 `.ics` 折行/VALARM屏蔽/RRULE展开 & `layoutColumnBlocks` 双车道防碰撞算法
    let sampleICS = """
    BEGIN:VCALENDAR\r
    VERSION:2.0\r
    BEGIN:VEVENT\r
    SUMMARY:飞书产品架构周\r
     会\r
    DTSTART;TZID=Asia/Shanghai:20261214T100000\r
    DTEND;TZID=Asia/Shanghai:20261214T113000\r
    RRULE:FREQ=WEEKLY;BYDAY=MO,TH;COUNT=4\r
    BEGIN:VALARM\r
    SUMMARY:闹钟内部标题应被忽略\r
    TRIGGER:-PT15M\r
    END:VALARM\r
    END:VEVENT\r
    END:VCALENDAR
    """
    let winStart = TimeZoneHelper.instant(year: 2026, month: 12, day: 14, hour: 0, minute: 0, in: tz)
    let winEnd = TimeZoneHelper.instant(year: 2026, month: 12, day: 20, hour: 23, minute: 59, in: tz)
    let icsEvents = IcsAndTimelineLayoutEngine.parseIcsEvents(
        icsText: sampleICS,
        subID: 1,
        sourceName: "飞书日历",
        color: "#3B6E8C",
        windowStart: winStart,
        windowEnd: winEnd,
        fallbackTimeZone: tz
    )
    expectEqual(icsEvents.count, 2, "RRULE WEEKLY BYDAY=MO,TH expands to 2 occurrences in week window")
    expectEqual(icsEvents.first?.summary, "飞书产品架构周会", "Unfolded SUMMARY preserved and nested VALARM SUMMARY ignored")

    // 首尾恰好相接（09:00-10:00 与 10:00-11:00）不算冲突；三块重叠（14:00-15:00 × 3）分 2 道并折叠 +1
    let layoutAdj = IcsAndTimelineLayoutEngine.layoutColumnBlocks([
        .init(startMinute: 540, endMinute: 600),
        .init(startMinute: 600, endMinute: 660)
    ], maxLanes: 2)
    expectEqual(layoutAdj.placements[0].hasConflict, false, "Touching blocks 09:00-10:00 & 10:00-11:00 have NO conflict")
    expectEqual(layoutAdj.placements[0].totalLanes, 1, "Touching blocks each occupy full single lane")

    let layoutOverlap = IcsAndTimelineLayoutEngine.layoutColumnBlocks([
        .init(startMinute: 840, endMinute: 900),
        .init(startMinute: 855, endMinute: 915),
        .init(startMinute: 860, endMinute: 890)
    ], maxLanes: 2)
    expectEqual(layoutOverlap.placements[0].hasConflict, true, "Overlapping blocks flagged with hasConflict")
    expectEqual(layoutOverlap.moreClusters.first?.count, 2, "Second lane folds 2 overflowing overlapping items into +N summary")

    // 7. 科学四象限拖拽调级撤销、空闲时间盒避让 ICS 会议 & 夕拾复盘顺延（保护循环锚点）
    store.selectDay(store.todayYMD)
    store.importLocalIcsContent(icsText: sampleICS, name: "飞书日历")
    let routineBreadListID = store.lists.first(where: { $0.kind == .bread })?.id
    let qTask = store.createTask(draft: TaskDraft(
        title: "四象限测试日常签",
        list_id: routineBreadListID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 25, hour: 0, minute: 0, in: tz)),
        priority: 0,
        duration_min: 45
    ))!
    expectEqual(EisenhowerQuadrant.classify(task: qTask, todayYMD: store.todayYMD, in: tz), .routine, "Future low-priority bread task starts in .routine")
    expect(store.moveTaskToQuadrant(qTask, quadrant: .urgentImportant), "Moved task to .urgentImportant")
    let movedQTask = store.todayTasks.first(where: { $0.realTaskID == qTask.realTaskID })
    expect(movedQTask != nil && (movedQTask?.priority ?? 0) >= 1, "Quadrant move elevated priority and scheduled to today")

    // SmartSlotPacker 避开 10:00-11:30 ICS 会议
    let thursdayIcs = icsEvents.filter { TimeZoneHelper.ymd(of: $0.start_iso, in: tz) == "2026-12-17" }
    let packedSlots = NaturalLanguageBatchEngine.packSmartDailySlots(
        dateYMD: "2026-12-17",
        tasksOnOrForDay: [movedQTask!],
        icsEvents: thursdayIcs,
        todayYMD: "2026-12-17",
        in: tz,
        now: baseNow
    )
    expect(!packedSlots.isEmpty, "SmartSlotPacker produced daily time-box slot")
    if let firstSlot = packedSlots.first {
        expect(!(firstSlot.startHM >= "10:00" && firstSlot.startHM < "11:30"), "SmartSlotPacker avoided 10:00-11:30 ICS busy window (got \(firstSlot.startHM))")
    }

    // 夕拾复盘：顺延未完非循环任务至明日，同时跳过循环网球任务不挪锚点
    let (ty, tm, td) = TimeZoneHelper.parseYMD(store.todayYMD)!
    let todayNineISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 0, in: tz))
    let recurTask = store.createTask(draft: TaskDraft(
        title: "每日网球挥拍不可被顺延挪锚",
        due_at: todayNineISO,
        recur: RecurRule(freq: .daily, interval: 1)
    ))!
    let deferredCount = store.saveEveningReview(
        dayYMD: store.todayYMD,
        reflectionText: "今日三言：架构清朗，落笔有神。",
        deferRemainingToTomorrow: true
    )
    expect(deferredCount >= 1, "Evening review deferred pending non-recurring tasks to tomorrow")
    expectEqual(store.selectedDayReview?.reflection_text, "今日三言：架构清朗，落笔有神。", "Evening reflection persisted in SQLite daily_reviews")
    let afterRecur = store.todayTasks.first(where: { $0.realTaskID == recurTask.realTaskID })
    expectEqual(afterRecur?.due_at, todayNineISO, "Recurring task due_at anchor untouched by evening batch deferral")

    // v3 JSON 备份导出与导入完整保留 countdowns / calendar_subscriptions / daily_reviews
    let backupFile = wsDir.appendingPathComponent("v3-backup.json")
    try store.exportStandaloneJSON(to: backupFile)
    let wsDir2 = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v22-restore-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir2) }
    let store2 = WorkspaceCoordinator(appSupportRoot: wsDir2, defaults: suiteDefaults, appVersion: "2.2.0")
    _ = try store2.importStandaloneJSON(from: backupFile)
    expectEqual(store2.countdowns.count, store.countdowns.count, "v3 backup restored countdowns")
    expectEqual(store2.calendarSubscriptions.count, store.calendarSubscriptions.count, "v3 backup restored calendar_subscriptions")
}

// MARK: - Suite 10: v2.2.1 全量审计加固回归测试（显隐层级记忆/坐标持久化/提醒联动平移与撤销/离线负ID投递迁移/ICS EXDATE与RECURRENCE-ID/专注累计/远端日历订阅同步/云端AI补时）

@MainActor
func runAuditHardeningV221Suite() throws {
    print("==> [10/10] Running v2.2.1 Audit Hardening Suite (PinMode Memory, Reminder Auto-Shift, EXDATE/RECURRENCE-ID, Focus Accumulation & CalSub Sync)...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v221-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteName = "gq.test.v221.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer { suiteDefaults.removePersistentDomain(forName: suiteName) }

    // 1. 桌面显式隐藏 / 唤回保留原驻留层级（DesktopWallpaper vs FloatingTop）及阶位/坐标跨重启持久化
    do {
        let s1 = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.2.1")
        s1.pinMode = .desktopWallpaper
        s1.desktopStage = .expanded
        s1.dockedEdgeRaw = "left"
        s1.saveWindowOrigin(x: 288, y: 164)
        s1.hideDesktopSticker()
        expectEqual(s1.pinMode, .menuBarOnly, "hideDesktopSticker transitions to .menuBarOnly")
        s1.showDesktopSticker()
        expectEqual(s1.pinMode, .desktopWallpaper, "showDesktopSticker restores .desktopWallpaper (never clobbers to floatingTop)")

        s1.pinMode = .floatingTop
        s1.hideDesktopSticker()
        s1.showDesktopSticker()
        expectEqual(s1.pinMode, .floatingTop, "showDesktopSticker restores .floatingTop when previously floatingTop")
    }
    do {
        let sRestart = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.2.1")
        expectEqual(sRestart.desktopStage, .expanded, "desktopStage .expanded persisted across app restart")
        expectEqual(sRestart.dockedEdgeRaw, "left", "dockedEdgeRaw persisted across app restart")
        expectEqual(sRestart.savedWindowOrigin?.x, 288, "savedWindowOrigin.x persisted across app restart")
        expectEqual(sRestart.savedWindowOrigin?.y, 164, "savedWindowOrigin.y persisted across app restart")
    }

    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.2.1")
    let storeTZ = store.activeTimeZone
    let (ty, tm, td) = TimeZoneHelper.parseYMD(store.todayYMD)!

    // 2. `remind_offset_min` SQLite 持久化 + 改期/光轴/朝排/复盘自动联动平移 `reminder_at` + Undo 原子回滚
    let tenAM = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 10, minute: 0, in: storeTZ))
    let nine45AM = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 45, in: storeTZ))
    let offsetTask = store.createTask(draft: TaskDraft(
        title: "带提前15分钟提醒的组会",
        plan_at: tenAM,
        reminder_at: nine45AM,
        remind_offset_min: 15
    ))!
    expectEqual(offsetTask.remind_offset_min, 15, "remind_offset_min persisted in SQLite on createTask")

    expect(store.scheduleTaskAtClock(offsetTask, dayYMD: store.todayYMD, hour: 15, quarterMinute: 30), "Rescheduled task to 15:30 on timeline")
    let at1530 = store.todayTasks.first(where: { $0.realTaskID == offsetTask.realTaskID })!
    expectEqual(TimeZoneHelper.hm(of: at1530.reminder_at, in: storeTZ), "15:15", "reminder_at auto-shifted to 15:15 (-15m) on clock reschedule")

    if let undoClock = store.undoStack.first {
        store.performUndo(undoClock)
    }
    let undoneClock = store.todayTasks.first(where: { $0.realTaskID == offsetTask.realTaskID })!
    expectEqual(TimeZoneHelper.hm(of: undoneClock.plan_at, in: storeTZ), "10:00", "Undo restored plan_at 10:00")
    expectEqual(TimeZoneHelper.hm(of: undoneClock.reminder_at, in: storeTZ), "09:45", "Undo restored reminder_at 09:45")

    store.rescheduleTask(undoneClock, dayOffsetFromToday: 1)
    let tomorrowYMD = TimeZoneHelper.shiftYMD(store.todayYMD, days: 1)
    store.selectDay(tomorrowYMD)
    let tmrTask = store.selectedDayTasks.first(where: { $0.realTaskID == offsetTask.realTaskID })!
    expectEqual(TimeZoneHelper.ymd(of: tmrTask.reminder_at, in: storeTZ), tomorrowYMD, "rescheduleTask(+1d) shifted reminder_at date to tomorrow")
    expectEqual(TimeZoneHelper.hm(of: tmrTask.reminder_at, in: storeTZ), "09:45", "rescheduleTask(+1d) preserved 09:45 reminder clock")

    let appliedSlots = store.applyDailyPlanSlots([
        DailyPlanSlot(selected: true, taskId: tmrTask.realTaskID, title: tmrTask.title, startHM: "16:00", endHM: "16:45", reason: "下午空档")
    ], dateYMD: tomorrowYMD)
    expectEqual(appliedSlots, 1, "applyDailyPlanSlots updated 1 task")
    let slotShifted = store.selectedDayTasks.first(where: { $0.realTaskID == offsetTask.realTaskID })!
    expectEqual(TimeZoneHelper.hm(of: slotShifted.reminder_at, in: storeTZ), "15:45", "applyDailyPlanSlots shifted reminder_at to 15:45")
    store.selectDay(store.todayYMD)

    // 3. 离线 `negID -> serverID` 转正时迁移 `reminder_deliveries`，杜绝联机同步后重复响铃
    let cacheDB = try SQLiteDatabase(path: ":memory:")
    let cacheRepo = try LocalTaskRepository(db: cacheDB, seedStarterDataIfEmpty: false)
    let tempKey = "tmp_offline_rem_1"
    let tenAMShanghai = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 21, hour: 10, minute: 0, in: tz))
    let nine45AMShanghai = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 21, hour: 9, minute: 45, in: tz))
    let offlineCreated = try cacheRepo.createTask(
        draft: TaskDraft(title: "离线已响铃任务", plan_at: tenAMShanghai, reminder_at: nine45AMShanghai, remind_offset_min: 15),
        in: tz,
        useNegativeTempID: true,
        clientTempID: tempKey
    )
    expect(offlineCreated.id < 0, "Allocated negative temp ID for offline online-cache task")
    try cacheRepo.markReminderDelivered(taskID: offlineCreated.id, reminderISO: nine45AMShanghai)
    try cacheRepo.enqueueMutation(MutationItem(mutation_id: "m_rem_mig", op: .taskCreate, temp_id: tempKey))
    try cacheRepo.completeOutboxPush(succeededMutationIDs: ["m_rem_mig"], idMap: [tempKey: 501], failuresByMutationID: [:])
    let dueAfterPromote = try cacheRepo.fetchDueUndeliveredReminders(
        now: TimeZoneHelper.instant(year: 2026, month: 12, day: 21, hour: 9, minute: 50, in: tz),
        in: tz
    )
    expect(!dueAfterPromote.contains(where: { $0.realTaskID == 501 }), "Migrated reminder_deliveries prevents duplicate firing after negID -> 501 promotion")

    // 4. RFC 5545 `.ics` 多值/多行 `EXDATE` 与乱序（前置）`RECURRENCE-ID` 单次改期覆写去重
    let rfc5545OverrideICS = """
    BEGIN:VCALENDAR\r
    VERSION:2.0\r
    BEGIN:VEVENT\r
    UID:team-standup-2026@guoqian\r
    RECURRENCE-ID;TZID=Asia/Shanghai:20261216T090000\r
    DTSTART;TZID=Asia/Shanghai:20261216T110000\r
    DTEND;TZID=Asia/Shanghai:20261216T113000\r
    SUMMARY:晨会改至11点\r
    END:VEVENT\r
    BEGIN:VEVENT\r
    UID:team-standup-2026@guoqian\r
    DTSTART;TZID=Asia/Shanghai:20261214T090000\r
    DTEND;TZID=Asia/Shanghai:20261214T093000\r
    RRULE:FREQ=DAILY;COUNT=4\r
    EXDATE;TZID=Asia/Shanghai:20261215T090000\r
    SUMMARY:每日晨会\r
    END:VEVENT\r
    END:VCALENDAR
    """
    let parsedOverrideEvents = IcsAndTimelineLayoutEngine.parseIcsEvents(
        icsText: rfc5545OverrideICS,
        subID: 9,
        sourceName: "研发日历",
        color: "#3B6E8C",
        windowStart: TimeZoneHelper.instant(year: 2026, month: 12, day: 14, hour: 0, minute: 0, in: tz),
        windowEnd: TimeZoneHelper.instant(year: 2026, month: 12, day: 18, hour: 23, minute: 59, in: tz),
        fallbackTimeZone: tz
    )
    expectEqual(parsedOverrideEvents.count, 3, "4-day RRULE minus 1 EXDATE with 1 RECURRENCE-ID override yields exactly 3 events")
    expect(!parsedOverrideEvents.contains(where: { TimeZoneHelper.ymd(of: $0.start_iso, in: tz) == "2026-12-15" }), "EXDATE 2026-12-15 excluded")
    let dec16Events = parsedOverrideEvents.filter { TimeZoneHelper.ymd(of: $0.start_iso, in: tz) == "2026-12-16" }
    expectEqual(dec16Events.count, 1, "RECURRENCE-ID override on 2026-12-16 deduplicated master occurrence (even when placed before master VEVENT)")
    expectEqual(dec16Events.first?.summary, "晨会改至11点", "RECURRENCE-ID override summary applied")
    expectEqual(TimeZoneHelper.hm(of: dec16Events.first?.start_iso, in: tz), "11:00", "RECURRENCE-ID override time 11:00 applied")

    // 5. 番茄钟自然结束落盘 `focus_minutes` + `saveEveningReview` 保留已累计专注时长不归零
    store.focusDurationMinutes = 1
    store.toggleFocusZipper(locked: true, taskTitle: "审计回归专注计时")
    for _ in 0..<60 {
        store.stepFocusSecond()
    }
    expectEqual(store.isFocusLocked, false, "Focus unlocked upon countdown reaching 0")
    expect((store.selectedDayReview?.focus_minutes ?? 0) >= 1, "Completed focus session persisted focus_minutes into daily_reviews")
    _ = store.saveEveningReview(dayYMD: store.todayYMD, reflectionText: "晚间复盘不覆盖白天的专注时长", deferRemainingToTomorrow: false)
    expect((store.selectedDayReview?.focus_minutes ?? 0) >= 1, "saveEveningReview preserved accumulated focus_minutes >= 1")

    // 6. 远端 `cal_subs` 基线落库与增量 `cal_sub` 删除同步
    try cacheRepo.replaceRemoteBaseline(
        lists: [],
        tags: [],
        tasks: [],
        todayRecurringCompletions: [],
        remoteCalendarSubscriptions: [RemoteCalendarSubscription(id: 88, url: "https://cal.example.com/team.ics", name: "团队日历", color: "#3B6E8C")]
    )
    let subsAfterBaseline = try cacheRepo.fetchCalendarSubscriptions()
    expect(subsAfterBaseline.contains(where: { $0.remote_id == 88 && $0.name == "团队日历" }), "Remote cal_sub #88 synced in baseline")
    try cacheRepo.applyIncrementalDelta(SyncPullResponse(
        epoch: 1,
        next_seq: 2,
        has_more: false,
        full_reset: false,
        today: store.todayYMD,
        revisions: [:],
        upserts: SyncUpsertPayload(),
        deletes: [SyncDeleteRecord(entity: "cal_sub", id: 88)]
    ))
    let subsAfterDelete = try cacheRepo.fetchCalendarSubscriptions()
    expect(!subsAfterDelete.contains(where: { $0.remote_id == 88 }), "Remote cal_sub #88 removed on incremental delete")

    // 7. 云端 `/ai/parse-batch` 仅日期草稿与本地时刻/提醒词元融合补全
    let rawNL = "明天上午9点半组会汇报 提前15分钟提醒"
    let tomorrowStr = TimeZoneHelper.shiftYMD(store.todayYMD, days: 1)
    let serverDateOnlyJSON = """
    {"tasks":[{"title":"组会汇报","plan_at":"\(tomorrowStr)","priority":1}]}
    """
    let serverDecoded = AiAssistantClient.decodeLLMTasksJSON(serverDateOnlyJSON, lists: store.lists, in: storeTZ)!
    let enriched = AiAssistantClient.enrichServerDraftsWithLocalTokens(
        serverDecoded,
        rawText: rawNL,
        lists: store.lists,
        tags: store.tags,
        in: storeTZ
    )
    expectEqual(TimeZoneHelper.hm(of: enriched.first?.planISO, in: storeTZ), "09:30", "Enriched date-only server draft with local 09:30 clock")
    expectEqual(enriched.first?.remindOffsetMin, 15, "Enriched date-only server draft with local 15m reminder offset")
    expectEqual(TimeZoneHelper.hm(of: enriched.first?.reminderISO, in: storeTZ), "09:15", "Enriched date-only server draft computed 09:15 reminderISO")
}

// MARK: - Suite 11: v2.2.2 UI交互/视觉层级/三拍空间动效回归测试（真实起落坐标飞果入签、子任务免幽灵飞果、渐进式折叠空间与一键昼夜圆幕换肤）

@MainActor
func runUiVisualMotionV222Suite() throws {
    print("==> [11/12] Running v2.2.2 UI Interaction, Progressive Stage & Spatial Flight Suite...")
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v222-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteName = "gq.test.v222.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer { suiteDefaults.removePersistentDomain(forName: suiteName) }

    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.2.2")
    let storeTZ = store.activeTimeZone
    let (ty, tm, td) = TimeZoneHelper.parseYMD(store.todayYMD)!
    let todayNoon = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 12, minute: 0, in: storeTZ))

    // 1. 渐进式展卷纵向空间折叠（静息收起番茄拉链条、一键折叠月历为单行周历带）
    expectEqual(store.isFocusZipperExpanded, false, "Idle focus zipper starts collapsed by default to save 38pt in Expanded stage")
    expectEqual(store.isExpandedCalendarCollapsed, false, "Expanded month calendar starts open by default")
    store.isFocusZipperExpanded = true
    expectEqual(store.isFocusZipperExpanded, true, "User can expand idle focus zipper from smart toolbar")
    store.toggleFocusZipper(locked: true, taskTitle: "空间减负专注测试")
    store.toggleFocusZipper(locked: false)
    expectEqual(store.isFocusZipperExpanded, false, "Unlocking focus zipper cleanly tucks idle bar back")
    store.isExpandedCalendarCollapsed = true
    expectEqual(store.isExpandedCalendarCollapsed, true, "Expanded calendar folds to single-row week ribbon on demand")

    // 2. 一键昼夜圆形帷幕换肤循环（宣纸昼光 -> 炉火夜读 -> 天青琉璃 -> 竹露茗笺 -> 庆生洒金 -> 靛夜星笺 -> 宣纸昼光）
    store.themeStyle = .solarPaper
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .emberNight, "cycleThemeWithCurtain transitions solarPaper -> emberNight")
    expectEqual(store.activeThemeReveal?.previousTheme, .solarPaper, "activeThemeReveal records previous theme style")
    expect(abs((store.activeThemeReveal?.originNormX ?? 0) - 0.93) <= 0.01, "activeThemeReveal records exact button originNormX")
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .morningGlass, "cycleThemeWithCurtain transitions emberNight -> morningGlass")
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .bambooGrove, "cycleThemeWithCurtain transitions morningGlass -> bambooGrove")
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .festiveGilded, "cycleThemeWithCurtain transitions bambooGrove -> festiveGilded")
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .indigoStarlight, "cycleThemeWithCurtain transitions festiveGilded -> indigoStarlight")
    store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.44)
    expectEqual(store.themeStyle, .solarPaper, "cycleThemeWithCurtain wraps indigoStarlight -> solarPaper")

    // 3. 三拍真实空间坐标抛物线飞果入签（从被点勾选钮真实坐标飞向竹签空槽；子任务勾选不产生幽灵顶签飞果）
    store.updateNextSkewerTailSlotNorm(x: 0.71, y: 0.12)
    expect(abs(store.nextSkewerTailSlotNormX - 0.71) <= 0.005, "ProgressSkewer tail slot X coordinate recorded")
    expect(abs(store.nextSkewerTailSlotNormY - 0.12) <= 0.005, "ProgressSkewer tail slot Y coordinate recorded")

    let parentTask = store.createTask(draft: TaskDraft(
        title: "四象限右下格测试果签",
        plan_at: todayNoon,
        priority: 0
    ))!
    let childTask = store.createTask(draft: TaskDraft(
        title: "竹签子步骤不触发顶栏幽灵飞果",
        parent_id: parentTask.realTaskID
    ))!
    store.toggleComplete(childTask, sourceNormX: 0.22, sourceNormY: 0.74)
    expect(store.activeFlight == nil, "Completing a subtask does not launch phantom flight to top ProgressSkewer")

    let latestParent = store.todayTasks.first(where: { $0.realTaskID == parentTask.realTaskID })!
    store.toggleComplete(latestParent, sourceNormX: 0.56, sourceNormY: 0.81)
    expect(store.activeFlight != nil, "Completing top-level task launches spatial FlyingFruitEvent")
    expect(abs((store.activeFlight?.startNormX ?? 0) - 0.56) <= 0.005, "Flight launches from exact quadrant checkbox X (0.56)")
    expect(abs((store.activeFlight?.startNormY ?? 0) - 0.81) <= 0.005, "Flight launches from exact quadrant checkbox Y (0.81)")
    expect(abs((store.activeFlight?.endNormX ?? 0) - 0.71) <= 0.005, "Flight lands at exact reported skewer tail slot X (0.71)")
    expect(abs((store.activeFlight?.endNormY ?? 0) - 0.12) <= 0.005, "Flight lands at exact reported skewer tail slot Y (0.12)")
}

// MARK: - Suite 12: v2.3.0 「四果百戏 · 专属微工坊」双端同构测试（延续链 prev_id、真串重排与拔签收印、网球14日落点、面包三炉七片、柠檬酸度计5m破冰与拖袋赋性）

@MainActor
func runFourFruitAteliersV23Suite() throws {
    print("==> [12/12] Running v2.3.0 Four-Fruit Signature Ateliers, Continuation Chains & Pocket Endowment Suite...")
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("guoqian_v230_\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: wsDir) }
    let suiteName = "com.guoqian.tests.v230.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer { suiteDefaults.removePersistentDomain(forName: suiteName) }

    let store = WorkspaceCoordinator(appSupportRoot: wsDir, defaults: suiteDefaults, appVersion: "2.3.0")
    let tz = store.activeTimeZone
    let todayYMD = store.todayYMD
    let (ty, tm, td) = TimeZoneHelper.parseYMD(todayYMD)!

    let hawListID = store.lists.first(where: { $0.kind == .tanghulu })!.id
    let tennisListID = store.lists.first(where: { $0.kind == .tennis })!.id
    let breadListID = store.lists.first(where: { $0.kind == .bread })!.id

    // 1. 糖葫芦线性延续链（A -> B -> C、从中间节点追加永远接在链尾、同清单保留、跨清单自动断链、软删解绑与前驱被占后的独立还原）
    let c1 = store.createTask(draft: TaskDraft(
        title: "整理第三章实验方案",
        list_id: hawListID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 0, in: tz))
    ))!
    store.toggleComplete(c1)
    let c2 = store.appendContinuationTask(after: c1, title: "跑通消融对比基线")!
    expectEqual(c2.prev_id, c1.realTaskID, "c2 links directly after c1")

    // 从链头 c1 发起追加：严守 AGENTS.md「新任务永远接在链的最后一颗后面」
    let c3 = store.appendContinuationTask(after: c1, title: "绘制显著性误差图")!
    expectEqual(c3.prev_id, c2.realTaskID, "Appending from head c1 attaches after tail c2")

    let chainSnap = store.chainMembers(for: c2)
    expectEqual(chainSnap.map(\.realTaskID), [c1.realTaskID, c2.realTaskID, c3.realTaskID], "Ordered chain members [c1, c2, c3]")
    let refreshedC2 = chainSnap[1]
    expectEqual(refreshedC2.chain?.pos, 2, "c2 chain pos == 2")
    expectEqual(refreshedC2.chain?.total, 3, "c2 chain total == 3")
    expectEqual(refreshedC2.chain?.lit, [true, false, false], "Chain lit reflects completion states")

    // 移到原清单是空操作、不断延续链；移到别的清单自动断链
    store.updateTask(refreshedC2, listID: .some(hawListID))
    expectEqual(store.chainMembers(for: refreshedC2).count, 3, "Moving to same list preserves continuation chain")

    let refreshedC3 = store.chainMembers(for: c1).last!
    store.updateTask(refreshedC3, listID: .some(breadListID))
    expectEqual(store.chainMembers(for: c1).map(\.realTaskID), [c1.realTaskID, c2.realTaskID], "Cross-list move detaches c3 from chain")

    // 软删中间节点自动解绑后继；若前驱随后接了新后继，还原旧节点时必须退化为独立任务（绝不一父挂双继）
    let c4 = store.appendContinuationTask(after: c1, title: "补充附录超参表")!
    expectEqual(c4.prev_id, c2.realTaskID, "c4 appended after new tail c2")
    let latestC2 = store.chainMembers(for: c1)[1]
    store.deleteTaskWithEraser(latestC2)
    let deleteC2Ticket = store.undoStack.first!
    expectEqual(store.chainMembers(for: c4).count, 1, "Successor c4 detached cleanly when c2 soft-deleted")

    let c5 = store.appendContinuationTask(after: c1, title: "抢占 c1 后继槽位的新环")!
    expectEqual(c5.prev_id, c1.realTaskID, "c5 lawfully claims c1 as predecessor")
    store.performUndo(deleteC2Ticket)
    let restoredC2 = store.chainMembers(for: latestC2).first!
    expect(restoredC2.prev_id == nil, "Restored c2 becomes standalone because c1 already acquired successor c5")
    expectEqual(store.chainMembers(for: c1).map(\.realTaskID), [c1.realTaskID, c5.realTaskID], "c1 maintains single linear successor c5")

    // 2. 糖葫芦项目子果重排与满串「拔签盖收印」陈列架归档
    let proj = store.createTask(draft: TaskDraft(title: "果签 v2.3 工坊验收", list_id: hawListID))!
    let subA = store.createTask(draft: TaskDraft(title: "子果A", list_id: hawListID, parent_id: proj.realTaskID))!
    let subB = store.createTask(draft: TaskDraft(title: "子果B", list_id: hawListID, parent_id: proj.realTaskID))!
    let subC = store.createTask(draft: TaskDraft(title: "子果C", list_id: hawListID, parent_id: proj.realTaskID))!

    store.reorderSubtasks(parentID: proj.realTaskID, orderedSubtaskIDs: [subC.id, subA.id, subB.id])
    expectEqual(store.subtasksByParent[proj.id]?.map(\.id), [subC.id, subA.id, subB.id], "reorderSubtasks persists custom berry order")

    store.toggleComplete(subC)
    store.toggleComplete(subA)
    store.toggleComplete(subB)
    expectEqual(store.pendingSealPromptTaskID, proj.realTaskID, "Completing last berry arms pendingSealPromptTaskID")

    let latestProj = store.tanghuluProjectTasks.first(where: { $0.realTaskID == proj.realTaskID })!
    store.sealTanghuluProject(latestProj)
    expectEqual(store.activeSealCeremonyTitle, "果签 v2.3 工坊验收", "Seal ceremony overlay activates with project title")
    expect(store.sealedSkewers.contains(where: { $0.id == proj.realTaskID && $0.berryCount == 3 }), "Sealed project hung onto short-rail skewer rack")
    store.dismissSealCeremony()
    expect(store.activeSealCeremonyTitle == nil, "dismissSealCeremony clears ceremony overlay immediately")

    // 3. 网球对打球场：发球定拍舱 + 14日落点轨迹带 + 回球推进下次发球预告
    let unruledServe = store.createTask(draft: TaskDraft(title: "晚间挥拍训练", list_id: tennisListID))!
    expect(store.unruledTennisTasks.contains(where: { $0.realTaskID == unruledServe.realTaskID }), "Unruled tennis task listed in serve setup bay")
    store.applyTennisServePreset(unruledServe, preset: .daily)
    expect(!store.unruledTennisTasks.contains(where: { $0.realTaskID == unruledServe.realTaskID }), "Serve preset graduates task out of unruled bay")

    let courtSnap1 = store.tennisCourtSnapshots.first(where: { $0.task.realTaskID == unruledServe.realTaskID })
    expect(courtSnap1 != nil, "Ruled tennis task enters court snapshots")
    expectEqual(courtSnap1?.cells14Days.count, 14, "Tennis trajectory strip renders 14 daily cells")
    expectEqual(courtSnap1?.cells14Days.last, .pendingToday, "Today cell starts as pendingToday before volley")

    if let ruledTask = courtSnap1?.task {
        store.toggleComplete(ruledTask)
        let courtSnap2 = store.tennisCourtSnapshots.first(where: { $0.task.realTaskID == unruledServe.realTaskID })
        expectEqual(courtSnap2?.cells14Days.last, .returned, "Completing today's serve marks today cell as returned")
        expect(courtSnap2?.nextServeLabel.contains("明日") == true, "Next serve toast advances to tomorrow")
    }

    // 4. 面包三炉烘焙坊：早/午/晚三炉时段分流、口粮配方幂等入炉与 7 片成条刻度
    let water1 = store.seedBreadStaplePreset(.morningWater)!
    let water2 = store.seedBreadStaplePreset(.morningWater)!
    expectEqual(water1.realTaskID, water2.realTaskID, "seedBreadStaplePreset is idempotent for active pending preset")
    expect(store.breadBakerySnapshot.morningTasks.contains(where: { $0.realTaskID == water1.realTaskID }), "08:00 staple routed to morning oven")

    let noonBread = store.createTask(draft: TaskDraft(
        title: "午饭后散步十分钟",
        list_id: breadListID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 13, minute: 15, in: tz))
    ))!
    let eveBread = store.createTask(draft: TaskDraft(
        title: "睡前温水泡脚",
        list_id: breadListID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 21, minute: 45, in: tz))
    ))!
    expect(store.breadBakerySnapshot.noonTasks.contains(where: { $0.realTaskID == noonBread.realTaskID }), "13:15 bread routed to noon oven")
    expect(store.breadBakerySnapshot.eveningTasks.contains(where: { $0.realTaskID == eveBread.realTaskID }), "21:45 bread routed to evening oven")
    store.toggleComplete(noonBread)
    expect(store.breadBakerySnapshot.sliceLitCount >= 1, "Baking a bread tile lights loaf slices")

    // 5. 柠檬鲜榨破冰台（酸度计 + 5m 破冰首步微专注）与「拖入果袋即赋性」一键撤销
    let fiveDaysAgoYMD = TimeZoneHelper.shiftYMD(todayYMD, days: -5)
    let (oy, om, od) = TimeZoneHelper.parseYMD(fiveDaysAgoYMD)!
    let sourTask = store.createTask(draft: TaskDraft(
        title: "补齐上月实验设备采购报销单",
        due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: oy, month: om, day: od, hour: 10, minute: 0, in: tz)),
        priority: 2
    ))!
    let acidBefore = store.lemonAciditySnapshot.totalAcidDegrees
    expect(acidBefore >= 5, "5-day overdue task contributes >= 5° to LemonAciditySnapshot")

    let sliceSub = store.sliceLemonIcebreaker(sourTask, startFiveMinFocus: true)
    expect(sliceSub != nil, "sliceLemonIcebreaker generates 5-minute starter slice subtask")
    expectEqual(sliceSub?.duration_min, 5, "Icebreaker slice duration_min == 5")
    expectEqual(store.isFocusLocked, true, "startFiveMinFocus locks 5-minute Pomodoro")
    expectEqual(store.activeFocusSessionMinutes, 5, "Active Pomodoro session uses 5-minute icebreaker override")
    expectEqual(store.focusDurationMinutes, 25, "User default focusDurationMinutes (25m) preserved without overwrite")
    store.toggleFocusZipper(locked: false)

    store.toggleComplete(sourTask)
    expectEqual(store.lemonAciditySnapshot.totalAcidDegrees, acidBefore - 5, "Squeezing sour task immediately lowers global acid degrees by 5°")

    // 拖入果袋赋性 + 循环任务锚点保护 + Undo 回滚
    let inboxTask = store.createTask(draft: TaskDraft(
        title: "整理桌面参考文献归档",
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 16, minute: 0, in: tz))
    ))!
    expect(inboxTask.list_id == nil, "Inbox task starts with nil list_id")
    let endowed = store.endowTaskIntoFruitPocket(inboxTask, targetFruit: .tennis)
    expectEqual(endowed, true, "endowTaskIntoFruitPocket succeeds for non-recurring pending task")
    expectEqual(store.pendingServeRuleTaskID, inboxTask.realTaskID, "Dropping into Tennis pocket arms inline serve preset prompt")
    let endowUndo = store.undoStack.first!
    store.performUndo(endowUndo)
    let revertedInbox = store.selectedDayTasks.first(where: { $0.realTaskID == inboxTask.realTaskID })
    expect(revertedInbox?.list_id == nil, "Undoing pocket endowment restores original nil inbox list_id")

    let recurGuardTask = store.createTask(draft: TaskDraft(
        title: "每日站会",
        list_id: tennisListID,
        due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 30, in: tz)),
        recur: RecurRule(freq: .daily, interval: 1)
    ))!
    expectEqual(store.endowTaskIntoFruitPocket(recurGuardTask, targetFruit: .bread), false, "Recurring tasks reject drag-to-pocket endowment to protect anchor")
}

// MARK: - Suite 13: v2.3.1 独立审计 20 项回归加固（Schema v4 旧库迁移、全字段撤销、Outbox prev_id 剥离、柠檬过滤、原子赋性撤销与连胜衰减）

@MainActor
func runAuditHardeningV231Suite() throws {
    print("==> [13/13] Running v2.3.1 Independent Audit Hardening (Schema v4 Migration, Full-Snapshot Undo, Outbox prev_id Rescue & Atelier Guards) Suite...")
    let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("gq_v231_audit_\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempRoot) }

    // 1. P0-1: 模拟旧版（无 prev_id / 无 remind_offset_min，user_version = 3）数据库升级至 Schema v4 零崩溃、零丢数
    let legacyPath = tempRoot.appendingPathComponent("legacy_v22.sqlite").path
    do {
        var rawConn: OpaquePointer?
        expectEqual(sqlite3_open(legacyPath, &rawConn), SQLITE_OK, "Open raw legacy SQLite file")
        if let c = rawConn {
            let legacyDDL = """
            CREATE TABLE lists (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'custom',
                color TEXT NOT NULL DEFAULT '#86632F',
                sort_order INTEGER NOT NULL DEFAULT 0,
                updated_at TEXT NOT NULL
            );
            CREATE TABLE tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL UNIQUE,
                color TEXT NOT NULL DEFAULT '#86632F',
                updated_at TEXT NOT NULL
            );
            CREATE TABLE tasks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                client_temp_id TEXT,
                list_id INTEGER,
                parent_id INTEGER,
                title TEXT NOT NULL,
                notes TEXT NOT NULL DEFAULT '',
                priority INTEGER NOT NULL DEFAULT 0,
                due_at TEXT,
                plan_at TEXT,
                reminder_at TEXT,
                duration_min INTEGER,
                bucket TEXT NOT NULL DEFAULT 'active',
                recur_json TEXT,
                status TEXT NOT NULL DEFAULT 'pending',
                completed_at TEXT,
                sort_order INTEGER NOT NULL DEFAULT 0,
                streak INTEGER NOT NULL DEFAULT 0,
                deleted_at TEXT,
                updated_at TEXT NOT NULL
            );
            INSERT INTO tasks (title, status, bucket, updated_at) VALUES ('老版本遗留果签', 'pending', 'active', '2026-12-01T00:00:00.000Z');
            PRAGMA user_version = 3;
            """
            expectEqual(sqlite3_exec(c, legacyDDL, nil, nil, nil), SQLITE_OK, "Seed legacy v3 schema without prev_id or remind_offset_min")
            sqlite3_close(c)
        }
    }

    let migratedDB = try SQLiteDatabase(path: legacyPath)
    let migratedRepo = try LocalTaskRepository(db: migratedDB, seedStarterDataIfEmpty: false)
    let tz = TimeZone.current
    let todayYMD = TimeZoneHelper.todayKey(in: tz)
    let migratedToday = try migratedRepo.fetchTasksForDay(todayYMD, todayYMD: todayYMD, in: tz)
    expect(migratedToday.contains(where: { $0.title == "老版本遗留果签" }), "Legacy DB upgraded smoothly to Schema v4 with existing task preserved")
    let postMigHead = try migratedRepo.createTask(draft: TaskDraft(title: "升级后首环", remind_offset_min: 15), in: tz)
    let postMigTail = try migratedRepo.createTask(draft: TaskDraft(title: "升级后次环", prev_id: postMigHead.id), in: tz)
    expectEqual(postMigTail.prev_id, postMigHead.id, "Upgraded legacy DB supports prev_id continuation chain writes")

    // 2. P0-5: retryPermanentErrorsInInbox 同时剥离载荷与本地临时行的 prev_id
    let rescueDB = try SQLiteDatabase(path: ":memory:")
    let rescueRepo = try LocalTaskRepository(db: rescueDB, seedStarterDataIfEmpty: false)
    let rescueListID = try rescueRepo.fetchLists(todayYMD: todayYMD, in: tz).first!.id
    let rescuePrev = try rescueRepo.createTask(draft: TaskDraft(title: "远端已删前驱", list_id: rescueListID), in: tz)
    let tmpChainKey = "tmp_chain_perm_err"
    let localTempChainTask = try rescueRepo.createTask(
        draft: TaskDraft(title: "跨清单失败延续链环", list_id: rescueListID, prev_id: rescuePrev.id),
        in: tz,
        useNegativeTempID: true,
        clientTempID: tmpChainKey
    )
    expectEqual(localTempChainTask.prev_id, rescuePrev.id, "Offline task starts with local prev_id")
    try rescueRepo.enqueueMutation(MutationItem(
        mutation_id: "m_perm_prev",
        op: .taskCreate,
        temp_id: tmpChainKey,
        payload: [
            "title": .string("跨清单失败延续链环"),
            "list_id": .int(rescueListID),
            "prev_id": .int(rescuePrev.id)
        ]
    ))
    try rescueRepo.completeOutboxPush(
        succeededMutationIDs: [],
        idMap: [:],
        failuresByMutationID: ["m_perm_prev": (status: 400, message: "Invalid cross-list prev_id")]
    )
    expectEqual(try rescueRepo.loadPermanentErrorOutbox().count, 1, "400 marks outbox item as permanent error")
    try rescueRepo.retryPermanentErrorsInInbox()
    let rescuedOutbox = try rescueRepo.loadOutbox(includePermanentErrors: true)
    expectEqual(rescuedOutbox.count, 1, "Rescued item returned to active outbox")
    expect(rescuedOutbox[0].item.payload?["list_id"] == nil, "retryPermanentErrorsInInbox stripped list_id")
    expect(rescuedOutbox[0].item.payload?["prev_id"] == nil, "retryPermanentErrorsInInbox stripped prev_id to break permanent error loop")
    let rescuedLocalRow = try rescueRepo.fetchTask(byID: localTempChainTask.id)
    expect(rescuedLocalRow?.list_id == nil && rescuedLocalRow?.prev_id == nil, "Local offline task row also cleared list_id and prev_id")

    // 3. P0-2, P1-1, P1-2, P1-6, P1-9, P1-11: WorkspaceCoordinator 状态机回归
    let suiteDefaults = UserDefaults(suiteName: "com.ccccmd.guoqiandesk.tests.v231.\(UUID().uuidString)")!
    let store = WorkspaceCoordinator(appSupportRoot: tempRoot.appendingPathComponent("ws"), defaults: suiteDefaults, appVersion: "2.3.1")
    let storeTZ = store.activeTimeZone
    let sToday = store.todayYMD
    let (ty, tm, td) = TimeZoneHelper.parseYMD(sToday)!
    let hawID = store.lists.first(where: { $0.kind == .tanghulu })!.id
    let tennisID = store.lists.first(where: { $0.kind == .tennis })!.id
    let lemonID = store.lists.first(where: { $0.kind == .lemon })!.id

    let chA = store.createTask(draft: TaskDraft(
        title: "链首实验",
        list_id: hawID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 10, minute: 0, in: storeTZ))
    ))!
    let chB = store.appendContinuationTask(after: chA, title: "链尾绘图")!
    expectEqual(chB.prev_id, chA.realTaskID, "chB linked after chA")

    store.resizeTaskDuration(chB, minutes: 60)
    store.performUndo(store.undoStack.first!)
    let chBAfterDurUndo = store.chainMembers(for: chA).last!
    expectEqual(chBAfterDurUndo.prev_id, chA.realTaskID, "Undo resizeTaskDuration preserves prev_id continuation link")

    _ = store.moveTaskToQuadrant(chBAfterDurUndo, quadrant: .urgentImportant)
    store.performUndo(store.undoStack.first!)
    let chBAfterQuadUndo = store.chainMembers(for: chA).last!
    expectEqual(chBAfterQuadUndo.prev_id, chA.realTaskID, "Undo moveTaskToQuadrant preserves prev_id continuation link")

    let origRecDue = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 9, minute: 0, in: storeTZ))
    let recQuadTask = store.createTask(draft: TaskDraft(
        title: "每日固定晨读",
        list_id: tennisID,
        due_at: origRecDue,
        priority: 0,
        recur: RecurRule(freq: .daily, interval: 1)
    ))!
    _ = store.moveTaskToQuadrant(recQuadTask, quadrant: .notUrgentImportant)
    let movedRec = store.todayTasks.first(where: { $0.realTaskID == recQuadTask.realTaskID })!
    expectEqual(movedRec.due_at, origRecDue, "moveTaskToQuadrant protects recurring task due_at anchor from shifting to tomorrow")
    expectEqual(movedRec.priority, 1, "moveTaskToQuadrant still updates recurring task priority")
    store.performUndo(store.undoStack.first!)
    let undoneRec = store.todayTasks.first(where: { $0.realTaskID == recQuadTask.realTaskID })!
    expect(undoneRec.recur != nil, "Undo moveTaskToQuadrant preserves recurring rule")

    // 软删链首直接撤销自动重连后继；拖链首入 [柠檬] 果袋单票原子撤销（还原清单 + 重连后继 + 清理 5m 破冰子任务）
    let latestChA = store.chainMembers(for: chA).first!
    store.deleteTaskWithEraser(latestChA)
    store.performUndo(store.undoStack.first!)
    expectEqual(store.chainMembers(for: chA).map(\.realTaskID), [chA.realTaskID, chB.realTaskID], "Immediate undo of soft-deleted predecessor re-attaches detached successor")

    let undoCountBeforeLemon = store.undoStack.count
    let freshChA = store.chainMembers(for: chA).first!
    expectEqual(store.endowTaskIntoFruitPocket(freshChA, targetFruit: .lemon), true, "Endow chA into Lemon pocket triggers non-destructive 5m icebreaker")
    expectEqual(store.undoStack.count, undoCountBeforeLemon + 1, "Dropping into Lemon pocket pushes exactly 1 atomic Undo ticket")
    let autoSlices = store.subtasksByParent[chA.realTaskID] ?? []
    expectEqual(autoSlices.count, 1, "Lemon pocket endowment auto-created 1 5m icebreaker subtask")
    expectEqual(autoSlices.first?.list_id, hawID, "Non-destructive Lemon icebreaker preserves parent Tanghulu list_id without mutating ownership")
    expectEqual(store.chainMembers(for: chA).map(\.realTaskID), [chA.realTaskID, chB.realTaskID], "Non-destructive Lemon icebreaker keeps continuation chain [chA, chB] unbroken")

    store.performUndo(store.undoStack.first!)
    expectEqual((store.subtasksByParent[chA.realTaskID] ?? []).count, 0, "Single atomic Undo removes auto-created 5m slice subtask without orphan")
    let restoredChain = store.chainMembers(for: chA)
    expectEqual(restoredChain.first?.list_id, hawID, "Atomic Undo preserves chA Tanghulu list_id")
    expectEqual(restoredChain.map(\.realTaskID), [chA.realTaskID, chB.realTaskID], "Atomic Undo keeps chain successor chB attached")

    // 柠檬破冰台排除改期至未来的任务与 someday 搁置任务
    let lemonToday = store.createTask(draft: TaskDraft(
        title: "今日待榨柠檬签",
        list_id: lemonID,
        due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 11, minute: 0, in: storeTZ))
    ))!
    expect(store.lemonAciditySnapshot.sortedSourTasks.contains(where: { $0.realTaskID == lemonToday.realTaskID }), "Today's Lemon task appears in icebreaker")
    store.rescheduleTask(lemonToday, dayOffsetFromToday: 1)
    expect(!store.lemonAciditySnapshot.sortedSourTasks.contains(where: { $0.realTaskID == lemonToday.realTaskID }), "Deferring Lemon task to tomorrow immediately removes it from icebreaker")

    let threeDaysAgo = TimeZoneHelper.shiftYMD(sToday, days: -3)
    let (oy3, om3, od3) = TimeZoneHelper.parseYMD(threeDaysAgo)!
    let lemonOverdue = store.createTask(draft: TaskDraft(
        title: "搁置暂缓陈酸签",
        list_id: lemonID,
        due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: oy3, month: om3, day: od3, hour: 10, minute: 0, in: storeTZ))
    ))!
    expect(store.lemonAciditySnapshot.sortedSourTasks.contains(where: { $0.realTaskID == lemonOverdue.realTaskID }), "Overdue task starts in icebreaker")
    store.applyTriageDecision(lemonOverdue, decision: .moveToSomeday)
    expect(!store.lemonAciditySnapshot.sortedSourTasks.contains(where: { $0.realTaskID == lemonOverdue.realTaskID }), "Moving overdue task to someday removes it from LemonAciditySnapshot")

    // applyTennisServePreset 拦截子任务，且周末创建的工作日发球自动对齐至下周一并联动平移提醒
    let subGuardParent = store.createTask(draft: TaskDraft(title: "网球父项", list_id: tennisID))!
    let subGuardChild = store.createTask(draft: TaskDraft(title: "网球子果", list_id: tennisID, parent_id: subGuardParent.realTaskID))!
    store.applyTennisServePreset(subGuardChild, preset: .daily)
    let fetchedChild = store.subtasksByParent[subGuardParent.realTaskID]?.first(where: { $0.realTaskID == subGuardChild.realTaskID })
    expect(fetchedChild?.recur == nil, "applyTennisServePreset rejects subtasks to uphold top-level recurrence invariant")

    let satDue = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 26, hour: 9, minute: 0, in: storeTZ))
    let satRem = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 26, hour: 8, minute: 45, in: storeTZ))
    let satServeTask = store.createTask(draft: TaskDraft(
        title: "周末建立的工作日晨练",
        list_id: tennisID,
        due_at: satDue,
        reminder_at: satRem,
        remind_offset_min: 15
    ))!
    store.applyTennisServePreset(satServeTask, preset: .weekdayMonFri)
    let alignedSnap = store.tennisCourtSnapshots.first(where: { $0.task.realTaskID == satServeTask.realTaskID })
    expectEqual(TimeZoneHelper.ymd(of: alignedSnap?.task.due_at, in: storeTZ), "2026-12-28", "Saturday .weekdayMonFri serve seed aligned to Monday 2026-12-28")
    expectEqual(TimeZoneHelper.ymd(of: alignedSnap?.task.reminder_at, in: storeTZ), "2026-12-28", "Reminder date shifted alongside aligned Monday seed")
    expectEqual(TimeZoneHelper.hm(of: alignedSnap?.task.reminder_at, in: storeTZ), "08:45", "Reminder clock 08:45 preserved after seed alignment")
}

// MARK: - Suite 14: 可选纪念特制版档案与开箱状态机测试

@MainActor
func runBirthdaySpecialEditionSuite() throws {
    print("--> Suite 14: Gift Edition Profile & Ceremony State Machine")

    let gift = BirthdayEditionProfile.embeddedGift
    expectEqual(gift.recipientName, "挚友", "Neutral gift recipientName is 挚友")
    expectEqual(gift.sealText, "岁岁常欢", "Neutral gift square seal text is 岁岁常欢")
    expectEqual(gift.birthdayMonth, 1, "Default neutral gift month is 1")
    expectEqual(gift.birthdayDay, 1, "Default neutral gift day is 1")
    expectEqual(gift.formattedBirthdayLabel, "1月1日", "Formatted neutral label is 1月1日")
    expect(gift.ageNumber == nil, "Gift profile does not expose nth birthday / age")
    expectEqual(gift.scrollHeadline, "祝你生日快乐", "Scroll headline uses neutral greeting")
    expectEqual(gift.ritualSeeds.count, 4, "4 seed tasks across the Four Fruits")

    expect(gift.isBirthday(ymd: "2026-01-01"), "2026-01-01 matches 01-01")
    expect(!gift.isBirthday(ymd: "2026-12-22"), "2026-12-22 is not 01-01")
    expectEqual(gift.daysUntilNextBirthday(from: "2026-01-01"), 0, "0 days remaining on exact day")
    expectEqual(gift.daysUntilNextBirthday(from: "2026-12-28"), 4, "4 days remaining from 12-28 to 01-01")
    expectEqual(gift.daysUntilNextBirthday(from: "2026-01-02"), 364, "Cross-year countdown wraps to next year")

    let leapProfile = gift.withMonthDay(month: 2, day: 29)
    expect(leapProfile.isBirthday(ymd: "2028-02-29"), "Leap year 2028 matches 02-29")
    expect(leapProfile.isBirthday(ymd: "2026-02-28"), "Common year 2026 gracefully matches 02-28 for Feb-29 birthday")
    expectEqual(leapProfile.anchorTargetYMD(referenceTodayYMD: "2027-03-01"), "2024-02-29", "Common-year Feb-29 birthday uses leap anchor 2024-02-29 without degrading to 02-28")
    expectEqual(leapProfile.daysUntilNextBirthday(from: "2028-02-28"), 1, "Day before leap-year Feb-29 has 1 day remaining")
    expectEqual(leapProfile.daysUntilNextBirthday(from: "2028-02-29"), 0, "Exact leap-year Feb-29 has 0 days remaining")

    // 3. 首次开箱自动引导：默认激活「庆生洒金」、精巧展卷 `.expanded`（默认折叠月历）、不混入假逾期欢迎任务、弹出三幕开屏礼匣
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-bday-\(UUID().uuidString)")
    let suiteName = "gq.test.bday.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        suiteDefaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: wsDir)
    }

    // 预写入旧版残留自定义日期，验证特制版启动时强制写死回归 12 月 26 日
    suiteDefaults.set(5, forKey: "gq.birthday.customMonth.v1")
    suiteDefaults.set(10, forKey: "gq.birthday.customDay.v1")

    let bStore = WorkspaceCoordinator(
        appSupportRoot: wsDir,
        defaults: suiteDefaults,
        appVersion: "2.4.0",
        enableBirthdayEditionBootstrap: true
    )
    expectEqual(bStore.birthdayProfile.birthdayMonth, 1, "Gift Edition locks to profile month 1")
    expectEqual(bStore.birthdayProfile.birthdayDay, 1, "Gift Edition locks to profile day 1")
    expectEqual(bStore.themeStyle, .festiveGilded, "First launch of Birthday Edition defaults to .festiveGilded theme")
    expectEqual(bStore.desktopStage, .expanded, "First launch of Birthday Edition opens in jewel-box .expanded stage")
    expect(bStore.isExpandedCalendarCollapsed, "First launch collapses 6x7 month calendar by default so window stays concise")
    expect(bStore.isBirthdayCeremonyPresented, "First launch automatically presents 3-Act Birthday Opening Ceremony")
    expectEqual(bStore.overdueTriageQueue.count, 0, "Birthday unboxing has 0 fake overdue starter clutter")
    expectEqual(bStore.todayTasks.count, 4, "Birthday unboxing seeds strictly the 4 curated Four-Fruit rituals")
    expectEqual(bStore.selectedDayPendingByFruit[.lemon, default: 0], 0, "Birthday unboxing keeps Lemon (overdue) count at 0 without misclassifying wishes as overdue")
    expect(gift.ritualSeeds.allSatisfy { $0.fruit != .lemon && $0.fruit != .tennis }, "Birthday seed tasks use only Project (.tanghulu) and Daily (.bread), never Overdue (.lemon) or unruled Recurring (.tennis)")
    expect(bStore.expandedSubtaskParentIDs.isEmpty, "Birthday unboxing keeps subtask skewer compact on launch")
    expectEqual(bStore.currentAtmosphericParticle, .birthdayGoldPetals, "Festive gilded theme activates 24K gold leaf & petal particles")
    expect(bStore.pinnedCountdowns.contains(where: { bStore.isRecipientBirthdayCountdown($0) && $0.title == "生日纪念" }), "Pinned countdown uses neutral title 生日纪念")

    // 3b. 零学习成本导航与全图形化任务编辑保存校验（点击果袋默认停留在与日历同步的标准列表、切回紧凑小卡自动解除隐藏过滤、支持图形化日期/时刻/提醒/重复编辑）
    bStore.basketFilter = .fruit(.tanghulu)
    expect(!bStore.isFruitAtelierActive, "Selecting a fruit tab defaults to standard calendar-synced list without hijacking view")
    bStore.desktopStage = .compact
    expectEqual(bStore.basketFilter, .all, "Collapsing to .compact automatically resets hidden fruit filter back to .all")
    bStore.desktopStage = .expanded

    if let editableTask = bStore.todayTasks.first(where: { $0.parent_id == nil && $0.status == .pending }) {
        let origYMD = TimeZoneHelper.ymd(of: editableTask.effectiveISO, in: bStore.activeTimeZone) ?? bStore.todayYMD
        bStore.applyDetailedTaskEdit(
            editableTask,
            title: editableTask.title,
            notes: editableTask.notes,
            priority: 1,
            listID: editableTask.list_id,
            hasDate: true,
            dateYMD: origYMD,
            hasTime: true,
            hour: 14,
            minute: 30,
            hasReminder: true,
            recurChoice: "daily"
        )
        let edited = bStore.todayTasks.first(where: { $0.id == editableTask.id })
        expectEqual(edited?.priority, 1, "applyDetailedTaskEdit updates priority")
        expectEqual(TimeZoneHelper.hm(of: edited?.effectiveISO, in: bStore.activeTimeZone), "14:30", "applyDetailedTaskEdit updates wall-clock HH:mm to 14:30")
        expectEqual(TimeZoneHelper.hm(of: edited?.reminder_at, in: bStore.activeTimeZone), "14:30", "applyDetailedTaskEdit enables punctual reminder_at")
        expectEqual(edited?.recur?.freq, .daily, "applyDetailedTaskEdit sets daily recurrence rule")

        if let recTask = edited {
            bStore.applyDetailedTaskEdit(
                recTask,
                title: recTask.title,
                notes: recTask.notes,
                priority: 0,
                listID: recTask.list_id,
                hasDate: true,
                dateYMD: origYMD,
                hasTime: false,
                hour: 9,
                minute: 0,
                hasReminder: false,
                recurChoice: "none"
            )
            let cleared = bStore.todayTasks.first(where: { $0.id == editableTask.id })
            expect(cleared?.recur == nil, "applyDetailedTaskEdit clears recurrence rule when recurChoice is none")
            expect(cleared?.reminder_at == nil, "applyDetailedTaskEdit clears reminder_at when hasReminder is false")
        }
    }

    let seededTitles = Set(bStore.todayTasks.map(\.title))
    for seed in gift.ritualSeeds {
        expect(seededTitles.contains(seed.title), "Ritual seed task '\(seed.title)' seeded on first unboxing")
    }
    let idempotentAdded = bStore.seedBirthdayRitualTasks(force: true)
    expectEqual(idempotentAdded, 0, "seedBirthdayRitualTasks is idempotent when pending rituals already exist")

    // 4. 拆封完成标记、从紧凑态重播后自动恢复紧凑态、非生辰日重启免打扰（倘若测试运行于 12-26 当日则已登记当日已播免重复打断）
    bStore.dismissBirthdayOpeningCeremony(markUnsealed: true)
    expect(!bStore.isBirthdayCeremonyPresented, "dismissBirthdayOpeningCeremony closes overlay")

    bStore.desktopStage = .compact
    bStore.replayBirthdayOpeningCeremony()
    expectEqual(bStore.desktopStage, .expanded, "Replaying ceremony from .compact temporarily expands to .expanded")
    bStore.dismissBirthdayOpeningCeremony(markUnsealed: true)
    expectEqual(bStore.desktopStage, .compact, "Dismissing replayed ceremony restores previous .compact stage")

    let bRestart = WorkspaceCoordinator(
        appSupportRoot: wsDir,
        defaults: suiteDefaults,
        appVersion: "2.4.0",
        enableBirthdayEditionBootstrap: true
    )
    expectEqual(bRestart.birthdayProfile.birthdayMonth, 1, "Birthday month 1 preserved across restart")
    expectEqual(bRestart.birthdayProfile.birthdayDay, 1, "Birthday day 1 preserved across restart")
    expect(!bRestart.isBirthdayCeremonyPresented, "Subsequent restart on same/non-birthday day after unsealing does not interrupt daily work")

    // 5. 完成任务触发 24K 金粉爆发、单张原子票据收纳微仪式（一键完整撤销）、以及重封礼匣重置种子
    if let ritualTask = bRestart.todayTasks.first(where: { $0.title == gift.ritualSeeds[1].title }) {
        bRestart.toggleComplete(ritualTask, sourceNormX: 0.12, sourceNormY: 0.58)
        expect(!bRestart.birthdaySparkleBursts.isEmpty, "Completing task emits 24K gold-sugar sparkle burst")
    }
    let duplicateAfterDone = bRestart.seedBirthdayRitualTasks(force: true)
    expectEqual(duplicateAfterDone, 0, "seedBirthdayRitualTasks does not duplicate rituals already completed today")

    for u in bRestart.undoStack { bRestart.dismissUndo(u.id) }
    let archivedCount = bRestart.archivePendingBirthdayRitualTasks()
    expectEqual(archivedCount, 3, "archivePendingBirthdayRitualTasks archives remaining 3 pending ritual tasks")
    expectEqual(bRestart.undoStack.count, 1, "Batch archive pushes strictly 1 atomic UndoTicket without overflowing undoStack")
    if let batchTicket = bRestart.undoStack.first {
        bRestart.performUndo(batchTicket)
        let restoredPending = bRestart.todayTasks.filter { $0.status == .pending }.count
        expectEqual(restoredPending, 3, "Undoing single batch ticket restores all 3 archived ritual tasks & subtasks")
    }

    _ = bRestart.archivePendingBirthdayRitualTasks()
    bRestart.resealBirthdayGiftForFirstOpen(presentImmediately: false)
    let bRecipientFirstOpen = WorkspaceCoordinator(
        appSupportRoot: wsDir,
        defaults: suiteDefaults,
        appVersion: "2.4.0",
        enableBirthdayEditionBootstrap: true
    )
    expect(bRecipientFirstOpen.isBirthdayCeremonyPresented, "resealBirthdayGiftForFirstOpen restores automatic first-open ceremony")
    expectEqual(bRecipientFirstOpen.todayTasks.filter { $0.status == .pending }.count, 3, "resealBirthdayGiftForFirstOpen re-seeds archived pending rituals for recipient")
}

// MARK: - Suite 15: v2.4.1 高端精品产品与系统架构闭环（EditionManifest 通道隔离、零分配 ISO8601、5000 行 SQL 窗口压测、跨页子父延迟链接、四果正交与六大能力黑洞闭环）

@MainActor
func runBoutiqueArchitectureV241Suite() throws {
    print("--> Suite 15: Boutique Product & Architecture Overhaul (EditionChannel, Zero-Alloc ISO, 5k SQL Benchmark, Cross-Page Sync & Ecosystem Closure)")

    // 1. EditionManifest 编码回环、六色东方文房主题独立性与 GitHubReleaseChecker 专属礼匣通道防覆盖隔离
    expectEqual(WorkspaceCoordinator.ThemeStyle.allCases.count, 6, "6 distinct Song-Dynasty stationery themes registered")
    let lightThemes = WorkspaceCoordinator.ThemeStyle.allCases.filter { !$0.isDark }
    let darkThemes = WorkspaceCoordinator.ThemeStyle.allCases.filter(\.isDark)
    expectEqual(lightThemes.count, 4, "4 distinct daylight paper/glaze themes (solarPaper, morningGlass, bambooGrove, festiveGilded)")
    expectEqual(darkThemes.count, 2, "2 distinct night lacquer/astral themes (emberNight, indigoStarlight)")
    expectEqual(Set(WorkspaceCoordinator.ThemeStyle.allCases.map(\.materialSubtitle)).count, 6, "Every theme has a unique material archetype subtitle")
    let manifestData = try JSONEncoder().encode(EditionManifest.customGiftEdition)
    let decodedManifest = try JSONDecoder().decode(EditionManifest.self, from: manifestData)
    expectEqual(decodedManifest.channel, .giftLocked, "Custom gift manifest uses .giftLocked update channel")
    expectEqual(decodedManifest.releaseTagPrefix, "birthday-v", "Custom gift manifest locks tag prefix to birthday-v")
    expect(decodedManifest.isGiftEdition, "Custom gift manifest identifies as gift edition")
    expect(!EditionManifest.standardEdition.isGiftEdition, "Standard manifest does not activate gift edition")

    let sampleReleases: [GitHubReleaseChecker.ReleaseInfo] = [
        .init(tagName: "v9.9.9", htmlURL: "https://example.com/v9.9.9"),
        .init(tagName: "birthday-v2.4.0", htmlURL: "https://example.com/birthday-v2.4.0"),
        .init(tagName: "v2.4.2", htmlURL: "https://example.com/v2.4.2")
    ]
    let giftCheckSame = GitHubReleaseChecker.selectMatchingRelease(
        from: sampleReleases,
        currentVersion: "2.4.0",
        channel: .giftLocked,
        releaseTagPrefix: "birthday-v"
    )
    expectEqual(giftCheckSame.latest?.tagName, "birthday-v2.4.0", "Gift-locked channel ignores standard v9.9.9 release")
    expectEqual(giftCheckSame.hasNewer, false, "Standard v9.9.9 never triggers update prompt on gift-locked v2.4.0")

    let releasesWithGiftUpgrade = sampleReleases + [
        .init(tagName: "birthday-v2.5.0", htmlURL: "https://example.com/birthday-v2.5.0")
    ]
    let giftCheckNewer = GitHubReleaseChecker.selectMatchingRelease(
        from: releasesWithGiftUpgrade,
        currentVersion: "2.4.0",
        channel: .giftLocked,
        releaseTagPrefix: "birthday-v"
    )
    expectEqual(giftCheckNewer.latest?.tagName, "birthday-v2.5.0", "Gift-locked channel picks matching birthday-v2.5.0")
    expectEqual(giftCheckNewer.hasNewer, true, "Gift-locked channel detects newer birthday-v2.5.0")

    let stdCheck = GitHubReleaseChecker.selectMatchingRelease(
        from: releasesWithGiftUpgrade,
        currentVersion: "2.4.0",
        channel: .standard,
        releaseTagPrefix: "v"
    )
    expectEqual(stdCheck.latest?.tagName, "v9.9.9", "Standard channel selects latest standard v* release and ignores birthday-v*")
    expectEqual(stdCheck.hasNewer, true, "Standard channel detects v9.9.9 > 2.4.0")

    // 2. 零分配 UTF-8 ISO8601 解析与格式化精度（Z / +08:00 / -07:00 / 闰日毫秒）
    let shTZ = TimeZone(identifier: "Asia/Shanghai")!
    let laTZ = TimeZone(identifier: "America/Los_Angeles")!
    let leapInstant = TimeZoneHelper.parseISO("2024-02-29T23:59:59.987Z")
    expect(leapInstant != nil, "Fast UTF-8 parser parses leap day 2024-02-29T23:59:59.987Z")
    if let leapInstant {
        expectEqual(TimeZoneHelper.formatISO(leapInstant), "2024-02-29T23:59:59.987Z", "Zero-alloc formatISO preserves exact millisecond round-trip")
        expectEqual(TimeZoneHelper.ymd(of: "2024-02-29T23:59:59.987Z", in: shTZ), "2024-03-01", "Shanghai wall-clock rolls leap night into 2024-03-01")
    }
    let plus8 = TimeZoneHelper.parseISO("2026-12-26T08:30:00+08:00")
    let utcSame = TimeZoneHelper.parseISO("2026-12-26T00:30:00Z")
    expectEqual(plus8, utcSame, "Fast UTF-8 parser handles +08:00 timezone offset accurately")
    let minus7 = TimeZoneHelper.parseISO("2026-07-04T17:15:00-07:00")
    let utcJuly = TimeZoneHelper.parseISO("2026-07-05T00:15:00Z")
    expectEqual(minus7, utcJuly, "Fast UTF-8 parser handles -07:00 timezone offset accurately")
    expectEqual(TimeZoneHelper.ymd(of: "2026-07-05T00:15:00Z", in: laTZ), "2026-07-04", "Cached Calendar resolves LA wall-clock date accurately")
    expect(TimeZoneHelper.parseISO("not-an-iso-date") == nil, "Malformed string returns nil safely")

    // 3. 跨页增量同步 `deferred_parent_links`（子任务先于父任务到达不丢父子关系，且 sync_seq 事务内原子提交）
    let syncDBFile = FileManager.default.temporaryDirectory.appendingPathComponent("gq_v241_sync_\(UUID().uuidString).sqlite")
    defer { try? FileManager.default.removeItem(at: syncDBFile) }
    let syncDB = try SQLiteDatabase(path: syncDBFile.path)
    let syncRepo = try LocalTaskRepository(db: syncDB, seedStarterDataIfEmpty: false)

    let childBeforeParent = TaskItem(
        id: 902,
        parent_id: 901,
        title: "跨页先到达的子任务",
        due_at: "2026-12-26T04:00:00.000Z"
    )
    try syncRepo.applyIncrementalDelta(
        SyncPullResponse(
            epoch: 3,
            next_seq: 11,
            has_more: true,
            full_reset: false,
            today: "2026-12-26",
            revisions: [:],
            upserts: SyncUpsertPayload(tasks: [childBeforeParent]),
            deletes: []
        ),
        syncEpoch: 3,
        syncSeq: 11
    )
    expectEqual(syncRepo.getMeta("sync_epoch"), "3", "Atomic sync_epoch=3 committed inside page-1 transaction")
    expectEqual(syncRepo.getMeta("sync_seq"), "11", "Atomic sync_seq=11 committed inside page-1 transaction")
    try expect(try syncRepo.fetchTask(byID: 902) != nil, "Out-of-order child #902 persisted safely without FK violation")

    let arrivingParent = TaskItem(
        id: 901,
        parent_id: nil,
        title: "跨页后到达的父任务",
        due_at: "2026-12-26T04:00:00.000Z"
    )
    try syncRepo.applyIncrementalDelta(
        SyncPullResponse(
            epoch: 3,
            next_seq: 20,
            has_more: false,
            full_reset: false,
            today: "2026-12-26",
            revisions: [:],
            upserts: SyncUpsertPayload(tasks: [arrivingParent]),
            deletes: []
        ),
        syncEpoch: 3,
        syncSeq: 20
    )
    expectEqual(syncRepo.getMeta("sync_seq"), "20", "Atomic sync_seq=20 committed inside page-2 transaction")
    let resolvedChildren = try syncRepo.fetchSubtasks(parentID: 901)
    expectEqual(resolvedChildren.map(\.id), [902], "deferred_parent_links automatically re-linked child #902 to parent #901 once parent arrived")

    // 4. 四果正交模型 + 六大功能闭环（暂缓、收集箱、自建清单 CRUD、近期 14 天、标签与截止日、回收站）+ 4000 行历史 SQL 窗口性能基准
    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v241-\(UUID().uuidString)")
    let suiteName = "gq.test.v241.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        suiteDefaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: wsDir)
    }

    let store = WorkspaceCoordinator(
        appSupportRoot: wsDir,
        defaults: suiteDefaults,
        appVersion: "2.4.0",
        enableBirthdayEditionBootstrap: false
    )
    let tz = store.activeTimeZone
    let today = store.todayYMD

    // 4a. 柠檬去实体清单化：`@柠檬` 不再将新建任务塞进柠檬清单，且默认欢迎种子无假柠檬项
    let parsedLemon = QuickCaptureParser.parse(
        raw: "明天整理季度总结 @柠檬 #复盘",
        lists: store.lists,
        tags: store.tags,
        in: tz,
        now: Date()
    )
    expect(parsedLemon.fruitKind == nil && parsedLemon.listId == nil, "@柠檬 is ignored as a manual destination list because Lemon is purely computed overdue state")
    expectEqual(parsedLemon.tagNames, ["复盘"], "#复盘 tag still parsed accurately")

    // 4b. 图形化新建任务（含独立截止日 `dueDateYMD` 与 `#标签` 绑定/编辑）+ 近期 14 天日程流
    let threeDaysLater = TimeZoneHelper.shiftYMD(today, days: 3)
    let sevenDaysLater = TimeZoneHelper.shiftYMD(today, days: 7)
    let createdDetailed = store.createDetailedTask(
        title: "提交年度精品架构评审稿",
        notes: "附性能压测曲线",
        priority: 2,
        listID: store.lists.first(where: { $0.kind == .tanghulu })?.id,
        hasDate: true,
        dateYMD: threeDaysLater,
        dueDateYMD: sevenDaysLater,
        hasTime: true,
        hour: 15,
        minute: 0,
        hasReminder: false,
        recurChoice: "none",
        tagNames: ["架构", "里程碑"],
        subtaskTitles: ["核对 SQLite EXPLAIN QUERY PLAN"]
    )
    expect(createdDetailed != nil, "createDetailedTask created project task with tags & deadline")
    if let task = createdDetailed {
        expectEqual(TimeZoneHelper.ymd(of: task.plan_at, in: tz), threeDaysLater, "plan_at set to scheduled date (+3d)")
        expectEqual(TimeZoneHelper.ymd(of: task.due_at, in: tz), sevenDaysLater, "due_at set to separate deadline (+7d)")
        expectEqual(Set(task.tags.map(\.name)), Set(["架构", "里程碑"]), "Initial tags bound on createDetailedTask")
        expect(store.upcomingDayGroups.contains(where: { $0.ymd == threeDaysLater && $0.items.contains(where: { $0.realTaskID == task.realTaskID }) }), "Upcoming 14-day stream surfaces +3d scheduled task")

        store.updateTaskTags(task, tagNames: ["架构", "已定稿"])
        let refreshed = store.upcomingDayGroups.flatMap(\.items).first(where: { $0.realTaskID == task.realTaskID })
        expectEqual(Set(refreshed?.tags.map(\.name) ?? []), Set(["架构", "已定稿"]), "updateTaskTags updates task tags cleanly")

        // 4c. 「暂缓 (Someday)」闭环：移入暂缓 -> 出现在 somedayTasks -> 一键排回今天
        store.moveTaskToSomeday(task)
        expect(store.somedayTasks.contains(where: { $0.realTaskID == task.realTaskID }), "moveTaskToSomeday places task into visible somedayTasks")
        if let somedayItem = store.somedayTasks.first(where: { $0.realTaskID == task.realTaskID }) {
            store.scheduleSomedayTaskToToday(somedayItem)
        }
        expect(!store.somedayTasks.contains(where: { $0.realTaskID == task.realTaskID }), "scheduleSomedayTaskToToday removes task from somedayTasks")
        expect(store.todayTasks.contains(where: { $0.realTaskID == task.realTaskID }), "scheduleSomedayTaskToToday schedules task onto today")
    }

    // 4d. 自建清单 CRUD（创建 -> 改名改色 -> 删除并安全归还任务至收集箱）
    let customList = store.createUserCustomList(name: "礼物筹备", color: "#B83B2A")
    expect(customList != nil, "createUserCustomList creates custom mineral-color list")
    if let cl = customList {
        let customTask = store.createDetailedTask(
            title: "挑选定制丝带包装",
            listID: cl.id,
            hasDate: true,
            dateYMD: today
        )!
        expectEqual(customTask.list_id, cl.id, "Task assigned to custom list")
        store.updateUserCustomList(id: cl.id, name: "季度项目筹备", color: "#9E6B24")
        expectEqual(store.lists.first(where: { $0.id == cl.id && $0.kind == .custom })?.name, "季度项目筹备", "updateUserCustomList renames custom list")
        store.basketFilter = .customList(cl.id)
        store.deleteUserCustomList(id: cl.id)
        expectEqual(store.basketFilter, .all, "Deleting active custom list resets basketFilter back to .all")
        let returnedInboxTask = store.todayTasks.first(where: { $0.realTaskID == customTask.realTaskID })
        expect(returnedInboxTask?.list_id == nil, "Deleting custom list preserves its tasks safely in Inbox (list_id == nil)")

        // 4e. 回收站闭环（软删进回收站 -> 还原 -> 再删 -> 清空回收站）
        if let toDelete = returnedInboxTask {
            store.deleteTaskWithEraser(toDelete)
            expect(store.trashItems.contains(where: { $0.id == toDelete.realTaskID }), "Soft-deleted task appears in store.trashItems")
            if let trashEntry = store.trashItems.first(where: { $0.id == toDelete.realTaskID }) {
                store.restoreTrashItem(trashEntry)
            }
            expect(store.todayTasks.contains(where: { $0.realTaskID == toDelete.realTaskID }), "restoreTrashItem brings task back from Trash")
            if let again = store.todayTasks.first(where: { $0.realTaskID == toDelete.realTaskID }) {
                store.deleteTaskWithEraser(again)
            }
            expect(!store.trashItems.isEmpty, "Trash has deleted item before emptyAllTrash")
            store.emptyAllTrash()
            expect(store.trashItems.isEmpty, "emptyAllTrash permanently clears Trash")
        }
    }

    // 4f. 菜单栏弹窗 `.compact` 收起同样重置隐藏过滤器 + FocusSessionStore 独立计时隔离
    store.popoverStage = .expanded
    store.primaryTab = .lists
    store.basketFilter = .someday
    store.popoverStage = .compact
    expectEqual(store.basketFilter, .all, "Collapsing menu-bar popoverStage to .compact resets hidden basketFilter to .all")
    expectEqual(store.primaryTab, .today, "Collapsing menu-bar popoverStage to .compact resets primaryTab to .today")
    store.toggleFocusZipper(locked: true)
    expect(store.focusSession.remainingSeconds > 0, "Isolated FocusSessionStore tracks active countdown seconds independently")
    store.toggleFocusZipper(locked: false)

    // 5. 4,000 行历史已完成任务压测：`reloadAllFromActiveRepo(forceAteliers: false)` 索引窗口化查询必须在 < 180ms 内完成
    let benchDB = try SQLiteDatabase(path: store.standaloneDBPath)
    defer { benchDB.close() }
    try benchDB.inTransaction { conn in
        let insTask = try SQLiteDatabase.prepare(
            conn,
            sql: """
            INSERT INTO tasks (title, notes, status, priority, due_at, completed_at, bucket, sort_order, updated_at)
            VALUES (?, '', 'done', 0, ?, ?, 'active', ?, ?);
            """
        )
        defer { sqlite3_finalize(insTask) }
        for i in 0..<4000 {
            let daysBack = 40 + (i % 720)
            let ymd = TimeZoneHelper.shiftYMD(today, days: -daysBack)
            let iso = "\(ymd)T09:00:00.000Z"
            sqlite3_reset(insTask)
            sqlite3_clear_bindings(insTask)
            SQLiteDatabase.bindText(insTask, index: 1, "历史归档事项 #\(i)")
            SQLiteDatabase.bindText(insTask, index: 2, iso)
            SQLiteDatabase.bindText(insTask, index: 3, iso)
            SQLiteDatabase.bindDouble(insTask, index: 4, Double(i))
            SQLiteDatabase.bindText(insTask, index: 5, iso)
            try SQLiteDatabase.stepDone(insTask, conn, context: "压测批量写入 #\(i)")
        }
    }
    // 预热一次再测稳态延迟
    store.reloadAllFromActiveRepo(forceAteliers: false)
    let t0 = CFAbsoluteTimeGetCurrent()
    store.reloadAllFromActiveRepo(forceAteliers: false)
    let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
    print(String(format: "    [Benchmark] 4,000-row indexed reloadAllFromActiveRepo(forceAteliers: false): %.2f ms", elapsedMs))
    expect(elapsedMs < 180.0, "4,000-row indexed reload completes under 180ms budget (actual: \(String(format: "%.1f", elapsedMs))ms)")
}

// MARK: - 16. v2.4.2 全站东方文房零系统控件与多选整理 / 结构化速记回归套件

@MainActor
func runFullBespokeStationeryV242Suite() throws {
    print("--- [Suite 16] Full Bespoke Stationery & Batch / Structured QuickCapture (v2.4.2) ---")

    let wsDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v242-\(UUID().uuidString)")
    let suiteName = "gq.test.v242.\(UUID().uuidString)"
    let suiteDefaults = UserDefaults(suiteName: suiteName)!
    defer {
        suiteDefaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: wsDir)
    }

    let store = WorkspaceCoordinator(
        appSupportRoot: wsDir,
        defaults: suiteDefaults,
        appVersion: "2.4.0",
        enableBirthdayEditionBootstrap: false
    )
    let tz = store.activeTimeZone
    let today = store.todayYMD
    let hawID = store.lists.first(where: { $0.kind == .tanghulu })!.id
    let breadID = store.lists.first(where: { $0.kind == .bread })!.id

    // 1. 自建清单创建与持久化拖拽/上下排序 `reorderUserCustomLists`
    let clA = store.createUserCustomList(name: "科研稿件", color: "#2D5A7B")!
    let clB = store.createUserCustomList(name: "生活采买", color: "#3A6B5C")!
    store.reorderUserCustomLists(orderedIDs: [clB.id, clA.id])
    let orderedCustomIDs = store.lists.filter { $0.kind == .custom }.map(\.id)
    expectEqual(orderedCustomIDs, [clB.id, clA.id], "reorderUserCustomLists persists exact custom list sort_order")

    // 2. 结构化速记 `QuickCaptureOverrides`：正文含邮箱 `@` 与感叹号 `!` 时，绝不丢失显式点选的清单、排期日与优先级；显式收集箱覆盖当前过滤篮
    let fourDaysLater = TimeZoneHelper.shiftYMD(today, days: 4)
    let structuredEmailTask = store.quickAdd(
        rawInput: "发邮件给 wang@corp.com 确认封面打样",
        overrides: .init(
            explicitDateYMD: fourDaysLater,
            explicitListSelection: .listID(clA.id),
            explicitPriority: 1
        )
    )
    expect(structuredEmailTask != nil, "quickAdd with QuickCaptureOverrides creates task cleanly when title contains email @")
    if let stTask = structuredEmailTask {
        expectEqual(stTask.list_id, clA.id, "Explicit custom list selection preserved despite @ in email address")
        expectEqual(TimeZoneHelper.ymd(of: stTask.plan_at, in: tz), fourDaysLater, "Explicit date override applied in account timezone")
        expectEqual(stTask.priority, 1, "Explicit priority=1 preserved via QuickCaptureOverrides")
        expect(stTask.title.contains("wang@corp.com"), "Email address preserved intact in task title")
    }

    store.basketFilter = .fruit(.tanghulu)
    let forcedInboxTask = store.quickAdd(
        rawInput: "随手记一条灵感",
        overrides: .init(explicitListSelection: .inbox)
    )
    expect(forcedInboxTask?.list_id == nil, "Explicit .inbox override places task in Inbox even while viewing Tanghulu filter")
    store.basketFilter = .all

    // 3. `nextMondayYMD` 跨周边界校验（周日 -> 次日周一 +1d；周一 -> 下周一 +7d）
    expectEqual(store.nextMondayYMD(from: "2026-12-27"), "2026-12-28", "Sunday resolves nextMondayYMD to tomorrow (+1d)")
    expectEqual(store.nextMondayYMD(from: "2026-12-21"), "2026-12-28", "Monday resolves nextMondayYMD to next week's Monday (+7d)")
    expectEqual(store.nextMondayYMD(from: "2026-12-23"), "2026-12-28", "Wednesday resolves nextMondayYMD to upcoming Monday (+5d)")

    let inspectDB = try SQLiteDatabase(path: store.standaloneDBPath)
    defer { inspectDB.close() }
    let inspectRepo = try LocalTaskRepository(db: inspectDB, seedStarterDataIfEmpty: false)

    // 4. 多选条 `performUserBatchAction`：
    //    (a) 移到原清单是空操作、不断延续链（严守 AGENTS.md）；移到别的清单才断链，且单步撤销完整恢复原清单与延续链
    let chainA = store.createTask(draft: TaskDraft(title: "延续链首果", list_id: hawID))!
    let chainB = store.appendContinuationTask(after: chainA, title: "延续链次果")!
    expectEqual(chainB.prev_id, chainA.realTaskID, "Continuation chain linked before batch move")

    let sameListRes = store.performUserBatchAction(
        taskIDs: [chainA.realTaskID, chainB.realTaskID],
        action: .moveList(hawID)
    )
    expectEqual(sameListRes.affected, 0, "Moving tasks to their existing list is a strict no-op (affected == 0)")
    let chainBAfterNoop = try inspectRepo.fetchTask(byID: chainB.realTaskID)
    expectEqual(chainBAfterNoop?.prev_id, chainA.realTaskID, "Same-list batch move never breaks continuation chain")

    let crossListRes = store.performUserBatchAction(
        taskIDs: [chainA.realTaskID],
        action: .moveList(breadID)
    )
    expect(crossListRes.affected >= 1, "Cross-list batch move updates task list")
    let chainBAfterBreak = try inspectRepo.fetchTask(byID: chainB.realTaskID)
    expect(chainBAfterBreak?.prev_id == nil, "Cross-list batch move detaches continuation successor cleanly")

    if let undoMoveTicket = store.undoStack.first {
        store.performUndo(undoMoveTicket)
    }
    let chainARestored = try inspectRepo.fetchTask(byID: chainA.realTaskID)
    let chainBRestored = try inspectRepo.fetchTask(byID: chainB.realTaskID)
    expectEqual(chainARestored?.list_id, hawID, "Undo batch move restores chainA list_id")
    expectEqual(chainBRestored?.prev_id, chainA.realTaskID, "Undo batch move re-links continuation chain prev_id")

    //    (b) 批量改期：只换日期、保留原具体时刻 `(14:35)`，且自动跳过循环任务并计入 `skippedRecurring`
    guard let (ty, tm, td) = TimeZoneHelper.parseYMD(today) else { return }
    let timedTask = store.createTask(draft: TaskDraft(
        title: "下午两点三十五分评审",
        list_id: breadID,
        plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 14, minute: 35, in: tz))
    ))!
    let recurringTask = store.createDetailedTask(
        title: "每日晨跑循环",
        listID: store.lists.first(where: { $0.kind == .tennis })?.id,
        hasDate: true,
        dateYMD: today,
        hasTime: true,
        hour: 7,
        minute: 30,
        recurChoice: "daily"
    )!
    let nextMon = store.nextMondayYMD(from: today)
    let reschedOutcome = store.performUserBatchAction(
        taskIDs: [timedTask.realTaskID, recurringTask.realTaskID],
        action: .reschedule(targetYMD: nextMon, label: "下周一")
    )
    expectEqual(reschedOutcome.affected, 1, "Batch reschedule updates 1 non-recurring task")
    expectEqual(reschedOutcome.skippedRecurring, 1, "Batch reschedule skips 1 recurring task and reports skippedRecurring=1")
    if let updatedTimed = try inspectRepo.fetchTask(byID: timedTask.realTaskID),
       let pISO = updatedTimed.plan_at,
       let dt = TimeZoneHelper.parseISO(pISO, defaultTimeZone: tz) {
        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
        expectEqual(wp.ymd, nextMon, "Batch reschedule shifts date to nextMondayYMD")
        expectEqual(wp.hour, 14, "Batch reschedule preserves original hour (14)")
        expectEqual(wp.minute, 35, "Batch reschedule preserves original minute (35)")
    }
    if let untouchedRecur = try inspectRepo.fetchTask(byID: recurringTask.realTaskID) {
        expectEqual(TimeZoneHelper.ymd(of: untouchedRecur.due_at, in: tz), today, "Recurring task anchor date remains untouched during batch reschedule")
    }

    //    (c) 批量删除 + 单张原子撤销凭条一键还原
    let delOutcome = store.performUserBatchAction(
        taskIDs: [chainA.realTaskID, timedTask.realTaskID],
        action: .delete
    )
    expectEqual(delOutcome.affected, 2, "Batch delete soft-deletes both selected tasks")
    expect(store.trashItems.contains(where: { $0.id == chainA.realTaskID }), "Batch-deleted task #1 enters Trash")
    expect(store.trashItems.contains(where: { $0.id == timedTask.realTaskID }), "Batch-deleted task #2 enters Trash")
    if let undoDelTicket = store.undoStack.first {
        store.performUndo(undoDelTicket)
    }
    expect(!store.trashItems.contains(where: { $0.id == chainA.realTaskID }), "Single atomic undo restores batch-deleted task #1")
    expect(!store.trashItems.contains(where: { $0.id == timedTask.realTaskID }), "Single atomic undo restores batch-deleted task #2")
}

// MARK: - Suite 17: OKLCH Color Harmony, WCAG 2.1 Contrast Gate & Zero-Occlusion QuickCapture (v3.0.1)

@MainActor
private func runColorHarmonyAndZeroOcclusionV301Suite() throws {
    print("--- [Suite 17] OKLCH Color Harmony, WCAG 2.1 Contrast Gate & Zero-Occlusion QuickCapture ---")

    func srgbLuminance(_ hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        func lin(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : Foundation.pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    func contrast(_ fg: String, _ bg: String) -> Double {
        let l1 = srgbLuminance(fg)
        let l2 = srgbLuminance(bg)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    struct ThemeAuditSpec {
        let name: String
        let bg: String
        let card: String
        let trayBg: String
        let ink: String
        let inkSoft: String
        let inkFaint: String
        let brand: String
        let brandDeep: String
        let brandSoft: String
        let statusJade: String
        let completedFill: String
        let sealVermilion: String
        let islandBg: String
        let islandInk: String
        let islandMuted: String
    }

    let specs: [ThemeAuditSpec] = [
        .init(name: "solarPaper", bg: "#FAF8F4", card: "#FDFCFA", trayBg: "#EFEAE1", ink: "#1F1D1A", inkSoft: "#4A453E", inkFaint: "#686158", brand: "#BE4436", brandDeep: "#962F23", brandSoft: "#F9EAE7", statusJade: "#2A7D60", completedFill: "#DFEFE8", sealVermilion: "#C4382B", islandBg: "#EFECE6", islandInk: "#1F1D1A", islandMuted: "#5F5950"),
        .init(name: "morningGlass", bg: "#F2F5F9", card: "#F9FBFD", trayBg: "#E6ECF3", ink: "#17212E", inkSoft: "#3E4E63", inkFaint: "#54657A", brand: "#356399", brandDeep: "#254A75", brandSoft: "#E5EEF9", statusJade: "#247A70", completedFill: "#DDF0ED", sealVermilion: "#C4382B", islandBg: "#E5ECF4", islandInk: "#17212E", islandMuted: "#526378"),
        .init(name: "bambooGrove", bg: "#F2F6F3", card: "#FAFCFA", trayBg: "#E5EDE7", ink: "#18221C", inkSoft: "#3D4F44", inkFaint: "#53675A", brand: "#2F6F55", brandDeep: "#20523D", brandSoft: "#E2EFE8", statusJade: "#2F6F55", completedFill: "#DFEFE6", sealVermilion: "#C4382B", islandBg: "#E4EDE7", islandInk: "#18221C", islandMuted: "#516458"),
        .init(name: "festiveGilded", bg: "#F6F3ED", card: "#FCFBF8", trayBg: "#ECE6DC", ink: "#221D17", inkSoft: "#4E453B", inkFaint: "#675C4F", brand: "#9E5A24", brandDeep: "#7A4317", brandSoft: "#F5E9D9", statusJade: "#2E785D", completedFill: "#E2EFE8", sealVermilion: "#C4382B", islandBg: "#EBE5DB", islandInk: "#221D17", islandMuted: "#63584C"),
        .init(name: "emberNight", bg: "#171615", card: "#1F1E1C", trayBg: "#121211", ink: "#EFECE6", inkSoft: "#BDB7AD", inkFaint: "#9A948A", brand: "#E2755E", brandDeep: "#F0927E", brandSoft: "#34211D", statusJade: "#58B895", completedFill: "#1F332B", sealVermilion: "#F0796B", islandBg: "#121211", islandInk: "#F2EFE9", islandMuted: "#A39D93"),
        .init(name: "indigoStarlight", bg: "#121721", card: "#1A212E", trayBg: "#0D121A", ink: "#EBF0F7", inkSoft: "#B2BFD1", inkFaint: "#91A1B7", brand: "#6EA4E8", brandDeep: "#93BEF2", brandSoft: "#1C2D45", statusJade: "#58BFA0", completedFill: "#193232", sealVermilion: "#F0796B", islandBg: "#0D121A", islandInk: "#EDF2F8", islandMuted: "#96A6BC")
    ]

    for sp in specs {
        expect(contrast(sp.ink, sp.bg) >= 12.5, "[\(sp.name)] ink vs bg >= 12.5:1")
        expect(contrast(sp.ink, sp.card) >= 12.5, "[\(sp.name)] ink vs card >= 12.5:1")
        expect(contrast(sp.inkSoft, sp.card) >= 7.0, "[\(sp.name)] inkSoft vs card >= 7.0:1")
        expect(contrast(sp.inkFaint, sp.card) >= 4.8, "[\(sp.name)] inkFaint vs card >= 4.8:1")
        expect(contrast(sp.inkFaint, sp.trayBg) >= 4.3, "[\(sp.name)] inkFaint vs trayBg >= 4.3:1")
        expect(contrast(sp.statusJade, sp.card) >= 4.8, "[\(sp.name)] statusJade vs card >= 4.8:1 (fixes WCAG low-contrast emerald)")
        expect(contrast(sp.statusJade, sp.completedFill) >= 3.5, "[\(sp.name)] statusJade checkmark vs completedFill >= 3.5:1")
        expect(contrast(sp.brandDeep, sp.brandSoft) >= 5.5, "[\(sp.name)] brandDeep vs brandSoft >= 5.5:1 (harmonious non-black selection)")
        expect(contrast(sp.islandInk, sp.islandBg) >= 12.0, "[\(sp.name)] islandInk vs islandBg >= 12.0:1")
        expect(contrast(sp.islandMuted, sp.islandBg) >= 4.9, "[\(sp.name)] islandMuted vs islandBg >= 4.9:1")

        // 语义警示色隔离：sealVermilion 必须属于朱砂红系（R 通道显著高于 G/B），严禁回退为绿或蓝
        var rgb: UInt64 = 0
        Scanner(string: sp.sealVermilion.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)).scanHexInt64(&rgb)
        let r = Int((rgb >> 16) & 0xFF)
        let g = Int((rgb >> 8) & 0xFF)
        let b = Int(rgb & 0xFF)
        expect(r > g + 60 && r > b + 70, "[\(sp.name)] sealVermilion strictly warm red/vermilion for destructive confirm & urgent priority")
    }

    // 连续录入 + Undo Toast 共存状态验证：新建待办不产生自遮挡 Toast，且含邮箱 @ 与显式清单覆盖项精确落库
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v301-\(UUID().uuidString)")
    let sName = "gq.test.v301.\(UUID().uuidString)"
    let sDef = UserDefaults(suiteName: sName)!
    defer {
        sDef.removePersistentDomain(forName: sName)
        try? FileManager.default.removeItem(at: dir)
    }
    let store = WorkspaceCoordinator(appSupportRoot: dir, defaults: sDef, appVersion: "3.0.1")
    let beforeUndoCount = store.undoStack.count
    let hawID = store.lists.first(where: { $0.kind == .tanghulu })!.id
    let created = store.quickAdd(
        rawInput: "给 wang@corp.com 发送方案终稿",
        overrides: .init(
            explicitDateYMD: TimeZoneHelper.shiftYMD(store.todayYMD, days: 1),
            explicitListSelection: .listID(hawID),
            explicitPriority: 2
        )
    )
    expect(created != nil, "Structured quickAdd creates task with email intact")
    expectEqual(created?.title, "给 wang@corp.com 发送方案终稿", "Email @corp.com preserved intact when explicit list override is selected")
    expectEqual(created?.list_id, hawID, "Explicit list selection routes to Project list")
    expectEqual(created?.priority, 2, "Explicit urgent priority applied")
    expectEqual(store.undoStack.count, beforeUndoCount, "quickAdd does not push self-occluding undo toast during rapid continuous entry")
}

// MARK: - Suite 18: v3.1.0 Three-Tier Optical Depth, Max-2 Pinned Countdown Cap, Triage Auto-Close & Evening Review Deferral

@MainActor
private func runOpticalDepthAndSmoothStageV310Suite() throws {
    print("--- [Suite 18] v3.1.0 Three-Tier Optical Depth, Max-2 Pinned Countdown Cap & UX Invariants ---")

    func srgbLuminance(_ hex: String) -> Double {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var val: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&val)
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        func lin(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : Foundation.pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    // 1. 全 6 套主题严格遵守三层光学物理景深：luminance(wellBg/trayBg) < luminance(bg) < luminance(card) < luminance(cardRaised)
    let elevationTiers: [(name: String, well: String, bg: String, card: String, raised: String)] = [
        ("solarPaper", "#EFEAE1", "#FAF8F4", "#FDFCFA", "#FFFFFF"),
        ("morningGlass", "#E6ECF3", "#F2F5F9", "#F9FBFD", "#FFFFFF"),
        ("bambooGrove", "#E5EDE7", "#F2F6F3", "#FAFCFA", "#FFFFFF"),
        ("festiveGilded", "#ECE6DC", "#F6F3ED", "#FCFBF8", "#FFFFFF"),
        ("emberNight", "#121211", "#171615", "#1F1E1C", "#2A2825"),
        ("indigoStarlight", "#0D121A", "#121721", "#1A212E", "#252F42")
    ]
    for tier in elevationTiers {
        let lWell = srgbLuminance(tier.well)
        let lBg = srgbLuminance(tier.bg)
        let lCard = srgbLuminance(tier.card)
        let lRaised = srgbLuminance(tier.raised)
        expect(lWell < lBg, "[\(tier.name)] sunken wellBg luminance < canvas bg luminance (no bright fog trench in dark mode)")
        expect(lBg < lCard, "[\(tier.name)] canvas bg luminance < card luminance")
        expect(lCard < lRaised, "[\(tier.name)] card luminance < cardRaised luminance")
    }

    // 2. 环境光影标题白话化 + 置顶倒数日最多保留 2 条硬约束 + 逾期整理末张自动收起 + 今日小结顺延开关保护循环锚点
    expectEqual(WorkspaceCoordinator.AmbientVisualIntensity.full.label, "丰富光影", "Full visual intensity uses plain Chinese title")
    expectEqual(WorkspaceCoordinator.AmbientVisualIntensity.subtle.label, "纯净省电", "Subtle visual intensity uses plain Chinese title")

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-v310-\(UUID().uuidString)")
    let sName = "gq.test.v310.\(UUID().uuidString)"
    let sDef = UserDefaults(suiteName: sName)!
    defer {
        sDef.removePersistentDomain(forName: sName)
        try? FileManager.default.removeItem(at: dir)
    }
    let store = WorkspaceCoordinator(appSupportRoot: dir, defaults: sDef, appVersion: "3.1.0", enableBirthdayEditionBootstrap: false)
    let tz = store.activeTimeZone
    let today = store.todayYMD

    let cd1 = store.saveCountdown(title: "倒数里程碑 A", targetYMD: TimeZoneHelper.shiftYMD(today, days: 10), fruitKind: .tanghulu, isPinned: true)
    let cd2 = store.saveCountdown(title: "倒数里程碑 B", targetYMD: TimeZoneHelper.shiftYMD(today, days: 20), fruitKind: .tennis, isPinned: true)
    let cd3 = store.saveCountdown(title: "倒数里程碑 C", targetYMD: TimeZoneHelper.shiftYMD(today, days: 30), fruitKind: .bread, isPinned: true)
    expect(cd1 != nil && cd2 != nil && cd3 != nil, "Created 3 countdown items")
    let pinnedCountdowns = store.countdowns.filter(\.is_pinned)
    expect(pinnedCountdowns.count <= 2, "saveCountdown enforces max-2 pinned countdown cap (actual: \(pinnedCountdowns.count))")
    expect(pinnedCountdowns.contains(where: { $0.id == cd3?.id }), "Newest pinned countdown C remains pinned")

    // 逾期整理最后一张处理后自动关闭 `isOverdueTriageOpen`
    let twoDaysAgo = TimeZoneHelper.shiftYMD(today, days: -2)
    if let (oy, om, od) = TimeZoneHelper.parseYMD(twoDaysAgo) {
        _ = store.createTask(draft: TaskDraft(
            title: "逾期整理自动收起测试项",
            due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: oy, month: om, day: od, hour: 9, minute: 30, in: tz))
        ))
        store.isOverdueTriageOpen = true
        while let firstOverdue = store.overdueTriageQueue.first {
            store.applyTriageDecision(firstOverdue, decision: .doToday)
        }
        expectEqual(store.isOverdueTriageOpen, false, "Processing last item in overdueTriageQueue auto-closes isOverdueTriageOpen")
    }

    // 今日小结顺延开关生效且绝不移动循环任务锚点
    store.selectDay(today)
    if let (ty, tm, td) = TimeZoneHelper.parseYMD(today) {
        let anchorISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: 8, minute: 30, in: tz))
        let pendingPlain = store.createTask(draft: TaskDraft(
            title: "待顺延普通事项",
            plan_at: anchorISO
        ))!
        let pendingRecur = store.createTask(draft: TaskDraft(
            title: "不可挪锚每日循环项",
            due_at: anchorISO,
            recur: RecurRule(freq: .daily, interval: 1)
        ))!
        let deferred = store.saveEveningReview(dayYMD: today, reflectionText: "今日节奏顺畅", deferRemainingToTomorrow: true)
        expect(deferred >= 1, "saveEveningReview(deferRemainingToTomorrow: true) defers pending non-recurring tasks")
        let tomorrow = TimeZoneHelper.shiftYMD(today, days: 1)
        store.selectDay(tomorrow)
        expect(store.selectedDayTasks.contains(where: { $0.realTaskID == pendingPlain.realTaskID }), "Deferred task moved to tomorrow")
        store.selectDay(today)
        let recurAfter = store.todayTasks.first(where: { $0.realTaskID == pendingRecur.realTaskID })
        expectEqual(recurAfter?.due_at, anchorISO, "Recurring task due_at anchor remains untouched by evening review deferral")
    }
}

// MARK: - Entry (驱动主线程 RunLoop，确保 `@MainActor` 状态机测试不死锁)

nonisolated(unsafe) var isFinished = false
Task { @MainActor in
    do {
        runTimeZoneSuite()
        runAlmanacAndHolidaySuite()
        runRecurrenceSuite()
        runQuickCaptureSuite()
        try runSQLiteRepositorySuite()
        try runOutboxAndWorkspaceCoordinatorSuite()
        try runSyncProtocolAndSemverSuite()
        try runVisualImpactV21Suite()
        try runShiGuangXuParityV22Suite()
        try runAuditHardeningV221Suite()
        try runUiVisualMotionV222Suite()
        try runFourFruitAteliersV23Suite()
        try runAuditHardeningV231Suite()
        try runBirthdaySpecialEditionSuite()
        try runBoutiqueArchitectureV241Suite()
        try runFullBespokeStationeryV242Suite()
        try runColorHarmonyAndZeroOcclusionV301Suite()
        try runOpticalDepthAndSmoothStageV310Suite()

        if CommandLine.arguments.contains("--e2e"),
           let e2eURL = ProcessInfo.processInfo.environment["GUOQIAN_E2E_URL"],
           !e2eURL.isEmpty {
            try await runLiveServerE2ESuite(baseURL: e2eURL)
        }
    } catch {
        failedAssertions += 1
        FileHandle.standardError.write(Data("✗ UNCAUGHT ERROR: \(error.localizedDescription)\n".utf8))
    }
    isFinished = true
}

while !isFinished {
    RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
}

print("========================================")
print("GuoQianDeskTestRunner Summary: \(passedAssertions) passed, \(failedAssertions) failed")
print("========================================")
if failedAssertions > 0 {
    exit(1)
}
