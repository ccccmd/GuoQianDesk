import Foundation
import GuoQianDeskCore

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

// MARK: - Suite 1: 时区换算与到期文案规矩

func runTimeZoneSuite() {
    print("==> [1/6] Running TimeZone & Due Badge Suite...")
    let shanghai = TimeZone(identifier: "Asia/Shanghai")!
    let la = TimeZone(identifier: "America/Los_Angeles")!

    // 拒绝非法越界日历日
    expect(TimeZoneHelper.parseYMD("2026-02-30") == nil, "2026-02-30 should be rejected")
    expect(TimeZoneHelper.parseYMD("2026-12-17") != nil, "2026-12-17 should be valid")

    // 同一 UTC 瞬时在上海是 26 号 02:00，在洛杉矶是 25 号 10:00
    let instant = TimeZoneHelper.parseISO("2026-11-25T18:00:00.000Z")!
    expectEqual(TimeZoneHelper.wallParts(of: instant, in: shanghai).ymd, "2026-11-26", "Shanghai date")
    expectEqual(TimeZoneHelper.wallParts(of: instant, in: la).ymd, "2026-11-25", "LA date")

    // AGENTS.md 铁律：未来到期写「N 天后到期」，绝不写「还剩 N 天」
    let futureISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 26, hour: 9, minute: 0, in: shanghai))
    let badge = TimeZoneHelper.dueBadgeText(effectiveISO: futureISO, todayYMD: "2026-12-17", in: shanghai)
    expectEqual(badge?.text, "9 天后到期", "Future due badge must read '9 天后到期'")
    expectEqual(badge?.overdueDays, 0, "Future due overdueDays must be 0")

    let overdueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 14, hour: 9, minute: 0, in: shanghai))
    let overdueBadge = TimeZoneHelper.dueBadgeText(effectiveISO: overdueISO, todayYMD: "2026-12-17", in: shanghai)
    expectEqual(overdueBadge?.text, "逾期 3 天", "Overdue badge text")
    expectEqual(overdueBadge?.overdueDays, 3, "Overdue days count")
}

// MARK: - Suite 2: 二十四节气、农历与法定调休

func runAlmanacAndHolidaySuite() {
    print("==> [2/6] Running Solar Almanac & CN Holiday Suite...")
    let alm = SolarAlmanac.compute(for: "2026-12-17")
    expect(alm != nil, "Almanac for 2026-12-17 should exist")
    expectEqual(alm?.currentTerm, "大雪", "2026-12-17 falls in 大雪")
    expectEqual(alm?.pentadOrder, "三候", "2026-12-17 is 大雪三候")
    expectEqual(alm?.nextTerm, "冬至", "Next solar term after 大雪 is 冬至")

    let dongzhi = SolarAlmanac.exactTermName(for: "2026-12-22") ?? SolarAlmanac.exactTermName(for: "2026-12-21")
    expectEqual(dongzhi, "冬至", "2026 冬至 exact day")

    // 2026-10-01 国庆放假，2026-10-10 周六调休补班
    expect(!CnHolidayCalendar.isWorkday("2026-10-01"), "2026-10-01 is National Day holiday")
    expect(CnHolidayCalendar.isWorkday("2026-10-10"), "2026-10-10 is makeup workday")
    expectEqual(CnHolidayCalendar.badge(for: "2026-10-10"), .makeup, "Makeup badge 班")
}

// MARK: - Suite 3: 循环推进引擎（月末锚点恢复 + 调休顺延）

func runRecurrenceSuite() {
    print("==> [3/6] Running Recurrence Engine Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let jan31 = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 1, day: 31, hour: 9, minute: 30, in: tz))
    let rule = RecurrenceEngine.withAnchor(RecurRule(freq: .monthly, interval: 1), dueISO: jan31)

    // 1月31日完成 -> 2月夹逼到 2026-02-28 09:30
    let febNext = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: jan31, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: febNext, in: tz), "2026-02-28", "Monthly 31st clamps to Feb 28")
    expectEqual(TimeZoneHelper.hm(of: febNext, in: tz), "09:30", "Preserves 09:30 wall clock")

    // 2月28日完成 -> 靠 anchor 自动恢复到 2026-03-31，绝不停在 28 号！
    let marNext = RecurrenceEngine.nextOccurrence(rule: rule, seedISO: febNext!, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: marNext, in: tz), "2026-03-31", "Monthly 31st restores to Mar 31 via anchor")

    // 法定工作日模式：周五 2026-12-18 推进 -> 跳过双休直达周一 2026-12-21
    let fri = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: 2026, month: 12, day: 18, hour: 9, minute: 0, in: tz))
    let workdayRule = RecurrenceEngine.withAnchor(
        RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday),
        dueISO: fri
    )
    let monNext = RecurrenceEngine.nextOccurrence(rule: workdayRule, seedISO: fri, in: tz)
    expectEqual(TimeZoneHelper.ymd(of: monNext, in: tz), "2026-12-21", "cn_workday skips weekend to Monday")
}

// MARK: - Suite 4: 一句话自然语言实时分词解析器

func runQuickCaptureSuite() {
    print("==> [4/6] Running QuickCapture NLP Parser Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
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

    let recurParsed = QuickCaptureParser.parse(
        raw: "每周一三五 晚上8点挥拍训练",
        lists: lists,
        tags: tags,
        in: tz,
        now: now
    )
    expectEqual(recurParsed.fruitKind, .tennis, "Recurring task auto-assigns to 网球 basket")
    expectEqual(recurParsed.recur?.byWeekday, [1, 3, 5], "Weekly Mon/Wed/Fri")
}

// MARK: - Suite 5: 单机 SQLite 仓储、父子级联、橡皮擦软删还原与快照往返

func runSQLiteRepositorySuite() throws {
    print("==> [5/6] Running Standalone SQLite Repository Suite...")
    let tz = TimeZone(identifier: "Asia/Shanghai")!
    let tempFile = FileManager.default.temporaryDirectory
        .appendingPathComponent("gq_test_\(UUID().uuidString).sqlite")
    defer { try? FileManager.default.removeItem(at: tempFile) }

    let db = try SQLiteDatabase(path: tempFile.path)
    let repo = try LocalTaskRepository(db: db, seedStarterDataIfEmpty: false)
    let today = "2026-12-17"

    let lists = try repo.fetchLists(todayYMD: today, in: tz)
    expectEqual(lists.count, 4, "Four default fruit lists seeded")

    let hawID = lists.first(where: { $0.kind == .tanghulu })!.id
    let parent = try repo.createTask(
        draft: TaskDraft(title: "发布桌面端 v1.0.0", list_id: hawID, priority: 2, tag_names: ["发布"]),
        in: tz
    )
    let child1 = try repo.createTask(
        draft: TaskDraft(title: "验证四果矢量绘制", list_id: hawID, parent_id: parent.id),
        in: tz
    )
    _ = try repo.createTask(
        draft: TaskDraft(title: "打包签名 .app", list_id: hawID, parent_id: parent.id),
        in: tz
    )

    let refreshedParent = try repo.fetchTask(byID: parent.id)!
    expectEqual(refreshedParent.subtasks, SubtaskSummary(done: 0, total: 2), "Subtasks 0/2")

    // 完成父任务级联完成子任务
    let now = TimeZoneHelper.instant(year: 2026, month: 12, day: 17, hour: 12, minute: 0, in: tz)
    _ = try repo.completeTask(id: parent.id, in: tz, now: now)
    let subsAfter = try repo.fetchSubtasks(parentID: parent.id)
    expect(subsAfter.allSatisfy { $0.status == .done }, "Cascaded subtask completion")

    // 软删与精准还原（先前已被单独删掉的保持删除）
    _ = try repo.uncompleteTask(id: parent.id)
    _ = try repo.softDeleteTask(id: child1.id)
    Thread.sleep(forTimeInterval: 0.01)
    let parentStamp = try repo.softDeleteTask(id: parent.id)
    try expect((try repo.fetchTask(byID: parent.id)) == nil, "Soft deleted parent hidden")

    try repo.restoreSoftDeletedTask(id: parent.id, deletedStamp: parentStamp)
    try expect((try repo.fetchTask(byID: parent.id)) != nil, "Restored parent visible")
    expectEqual((try repo.fetchSubtasks(parentID: parent.id)).count, 1, "Earlier separately deleted child remains deleted")

    // 快照导出与导入新库
    let snap = try repo.exportSnapshot(timezone: tz.identifier)
    let db2 = try SQLiteDatabase(path: ":memory:")
    let repo2 = try LocalTaskRepository(db: db2, seedStarterDataIfEmpty: false)
    try repo2.importSnapshot(snap)
    expectEqual((try repo2.fetchAllActiveTasks()).count, snap.tasks.count, "Snapshot round-trip preserves tasks")
}

// MARK: - Suite 6: 离线 Outbox `temp_id` 级联重写与语义化版本比较

func runSyncProtocolAndSemverSuite() throws {
    print("==> [6/6] Running Offline Outbox temp_id Rewrite & Semver Suite...")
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

    expect(GitHubReleaseChecker.compareSemver("1.1.0", isNewerThan: "1.0.0"), "1.1.0 > 1.0.0")
    expect(!GitHubReleaseChecker.compareSemver("1.0.0", isNewerThan: "1.0.0"), "1.0.0 == 1.0.0")
    expect(GuoQianAPIClient.isPrivateNetworkHost("192.168.3.202"), "LAN IP recognized")
    expect(GuoQianAPIClient.isPrivateNetworkHost("100.88.1.5"), "Tailscale IP recognized")
    expect(!GuoQianAPIClient.isPrivateNetworkHost("todo.example.com"), "Public host requires HTTPS")
}

// MARK: - Optional Live E2E Suite against GuoQian Fastify Server

func runLiveServerE2ESuite(baseURL: String) async throws {
    print("==> [E2E] Running Live Sync & CloudMerge Integration against \(baseURL)...")
    let api = GuoQianAPIClient()
    let origin = try GuoQianAPIClient.normalizeOrigin(baseURL, allowPrivateHTTP: true)

    let (health, ms) = try await api.checkHealth(origin: origin)
    expect(health.ok, "Server /api/v1/health ok (\(ms)ms)")

    let uname = "desk_e2e_\(Int.random(in: 10000...99999))"
    let auth = try await api.register(origin: origin, username: uname, password: "desk_password_2026")
    let session = AuthSession(origin: origin, token: auth.token, user: auth.user, allowPrivateHTTP: true)

    // 1. 准备含父子任务、标签、自建清单的本地单机库，验证一键合并上云 + 重复点击幂等去重
    let tz = TimeZoneHelper.resolve(auth.user.timezone)
    let standaloneDB = try SQLiteDatabase(path: ":memory:")
    let standaloneRepo = try LocalTaskRepository(db: standaloneDB, seedStarterDataIfEmpty: false)
    let localLists = try standaloneRepo.fetchLists(todayYMD: "2026-12-17", in: tz)
    let hawLocalID = localLists.first(where: { $0.kind == .tanghulu })!.id
    let customLocal = try standaloneRepo.createCustomList(name: "桌面灵感箱", color: "#C8362B")

    let pTask = try standaloneRepo.createTask(
        draft: TaskDraft(title: "单机积攒的项目串", list_id: hawLocalID, priority: 2, tag_names: ["桌面端"]),
        in: tz
    )
    _ = try standaloneRepo.createTask(
        draft: TaskDraft(title: "单机子任务山楂果", list_id: hawLocalID, parent_id: pTask.id),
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
    expectEqual(report1.pushedTasks, 3, "Pushed 3 tasks (parent + child + custom) to server")

    // 再次点击合并：应当 0 重复上传！
    let report2 = try await CloudMergeService.mergeStandaloneIntoCloud(
        standaloneRepo: standaloneRepo,
        apiClient: api,
        session: session
    )
    expectEqual(report2.pushedTasks, 0, "Idempotent second merge pushes 0 duplicates")

    // 2. 模拟离线 Outbox 连续创建父子任务并勾选完成，一次性 push + 增量 pull
    let pull0 = try await api.syncPull(session: session, epoch: nil, sinceSeq: nil)
    expect(pull0.full_reset, "Initial pull without cursor signals full_reset")

    let offlineMutations: [MutationItem] = [
        MutationItem(
            mutation_id: "e2e_m1_\(UUID().uuidString)",
            op: .taskCreate,
            temp_id: "tmp_e2e_parent",
            payload: ["title": .string("离线新建父签"), "priority": .int(1)]
        ),
        MutationItem(
            mutation_id: "e2e_m2_\(UUID().uuidString)",
            op: .taskCreate,
            temp_id: "tmp_e2e_child",
            payload: ["title": .string("离线新建子果"), "parent_id": .string("tmp_e2e_parent")]
        ),
        MutationItem(
            mutation_id: "e2e_m3_\(UUID().uuidString)",
            op: .taskComplete,
            target_id: .temp("tmp_e2e_child"),
            payload: [:]
        )
    ]
    let pushResp = try await api.syncPush(session: session, mutations: offlineMutations)
    expectEqual(pushResp.results.filter(\.ok).count, 3, "All 3 cascaded offline mutations succeeded")
    expect(pushResp.id_map["tmp_e2e_parent"] != nil && pushResp.id_map["tmp_e2e_child"] != nil, "Server returned temp_id mappings")

    let pullDelta = try await api.syncPull(session: session, epoch: pull0.epoch, sinceSeq: pull0.next_seq)
    expect(!pullDelta.full_reset, "Incremental pull after baseline is not full_reset")
    expect((pullDelta.upserts.tasks?.count ?? 0) >= 2, "Incremental pull returned newly pushed tasks")
}

// MARK: - Entry

let semaphore = DispatchSemaphore(value: 0)
Task {
    do {
        runTimeZoneSuite()
        runAlmanacAndHolidaySuite()
        runRecurrenceSuite()
        runQuickCaptureSuite()
        try runSQLiteRepositorySuite()
        try runSyncProtocolAndSemverSuite()

        if CommandLine.arguments.contains("--e2e"),
           let e2eURL = ProcessInfo.processInfo.environment["GUOQIAN_E2E_URL"],
           !e2eURL.isEmpty {
            try await runLiveServerE2ESuite(baseURL: e2eURL)
        }
    } catch {
        failedAssertions += 1
        FileHandle.standardError.write(Data("✗ UNCAUGHT ERROR: \(error.localizedDescription)\n".utf8))
    }
    semaphore.signal()
}
semaphore.wait()

print("========================================")
print("GuoQianDeskTestRunner Summary: \(passedAssertions) passed, \(failedAssertions) failed")
print("========================================")
if failedAssertions > 0 {
    exit(1)
}
