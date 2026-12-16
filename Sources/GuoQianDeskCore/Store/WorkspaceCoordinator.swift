import Combine
import Foundation

/// 单机本地模式与联机增量同步模式的统一工作区状态机（桌面贴纸与菜单栏签匣共用同一实例）。
@MainActor
public final class WorkspaceCoordinator: ObservableObject {
    // MARK: - 主题、驻留与折笺阶段枚举

    public enum ThemeStyle: String, CaseIterable, Codable, Sendable {
        case solarPaper   // 宣纸昼光
        case emberNight   // 炉火夜读（微火苗粒子 + 暖琥珀倒影）
        case morningGlass // 晴窗琉璃（高通透壁纸散景）

        public var title: String {
            switch self {
            case .solarPaper: return "宣纸昼光"
            case .emberNight: return "炉火夜读"
            case .morningGlass: return "晴窗琉璃"
            }
        }

        public var isDark: Bool {
            self == .emberNight
        }
    }

    public enum WindowPinMode: String, CaseIterable, Codable, Sendable {
        case desktopWallpaper // 钉在桌面壁纸层（写代码不挡窗口）
        case floatingTop      // 全局悬浮置顶
        case menuBarOnly      // 仅顶部菜单栏常驻

        public var label: String {
            switch self {
            case .desktopWallpaper: return "钉在桌面"
            case .floatingTop: return "悬浮置顶"
            case .menuBarOnly: return "仅菜单栏"
            }
        }
    }

    public enum CardStage: String, Equatable, Sendable {
        case edgeRibbon // 18pt 贴边竹签呼吸感应条
        case compact    // 336×296 紧凑桌面贴纸
        case expanded   // 368×628 展卷全览笺
    }

    public enum BasketFilter: Equatable, Hashable, Sendable {
        case all
        case fruit(FruitKind)
        case customList(Int)
    }

    public struct UndoTicket: Identifiable, Equatable, Sendable {
        public enum ActionKind: Equatable, Sendable {
            case completed(taskID: Int, prevDueAt: String?, completionRowID: Int?)
            case softDeleted(taskIDs: [Int], deletedStamp: String)
        }

        public let id: String
        public let message: String
        public let kind: ActionKind
        public let createdAt: Date
    }

    public struct FlyingFruitEvent: Identifiable, Equatable, Sendable {
        public let id: String
        public let taskKey: String
        public let fruit: FruitKind?
        public let colorHex: String?
    }

    // MARK: - Published UI 状态

    @Published public var storageMode: StorageMode
    @Published public var themeStyle: ThemeStyle {
        didSet { defaults.set(themeStyle.rawValue, forKey: Keys.themeStyle) }
    }
    @Published public var paperOpacity: Double {
        didSet { defaults.set(paperOpacity, forKey: Keys.paperOpacity) }
    }
    @Published public var pinMode: WindowPinMode {
        didSet { defaults.set(pinMode.rawValue, forKey: Keys.pinMode) }
    }
    @Published public var cardStage: CardStage = .compact

    @Published public var selectedDayYMD: String
    @Published public var viewingYear: Int
    @Published public var viewingMonth: Int
    @Published public var basketFilter: BasketFilter = .all
    @Published public var expandedSubtaskParentIDs: Set<Int> = []

    @Published public private(set) var todayYMD: String
    @Published public private(set) var almanac: SolarAlmanac.AlmanacSnapshot?
    @Published public private(set) var lists: [TaskList] = []
    @Published public private(set) var tags: [TaskTag] = []
    @Published public private(set) var todayTasks: [TaskItem] = []
    @Published public private(set) var selectedDayTasks: [TaskItem] = []
    @Published public private(set) var subtasksByParent: [Int: [TaskItem]] = [:]
    @Published public private(set) var monthGridDays: [String] = []
    @Published public private(set) var monthSummaries: [String: LocalTaskRepository.DaySummary] = [:]

    // 联机与存储状态
    @Published public private(set) var authSession: AuthSession?
    @Published public private(set) var standaloneDBPath: String
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var pendingOutboxCount: Int = 0
    @Published public private(set) var lastSyncText: String = "单机本地实时落盘"
    @Published public private(set) var syncErrorBanner: String?

    // 动效、撤销与拉链番茄专注舱状态
    @Published public private(set) var undoStack: [UndoTicket] = []
    @Published public private(set) var arrivingKeys: Set<String> = []
    @Published public private(set) var activeFlight: FlyingFruitEvent?
    @Published public private(set) var celebrationSealVisible: Bool = false

    @Published public var isFocusLocked: Bool = false
    @Published public var focusDurationMinutes: Int = 25
    @Published public private(set) var focusRemainingSeconds: Int = 25 * 60
    @Published public var focusBoundTaskTitle: String?

    // MARK: - 内部成员

    public let appVersion: String
    public let apiClient = GuoQianAPIClient()
    private let defaults: UserDefaults
    private let appSupportRoot: URL
    private var standaloneRepo: LocalTaskRepository
    private var onlineRepo: LocalTaskRepository?
    private var syncTimer: Timer?
    private var focusTimer: Timer?
    private var lastKnownRemoteTaskRev: Int?

    private enum Keys {
        static let storageMode = "gq.desk.storageMode"
        static let customStandaloneDir = "gq.desk.customStandaloneDir"
        static let themeStyle = "gq.desk.themeStyle"
        static let paperOpacity = "gq.desk.paperOpacity"
        static let pinMode = "gq.desk.pinMode"
    }

    public init(
        appSupportRoot: URL? = nil,
        defaults: UserDefaults = .standard,
        appVersion: String = "1.0.0"
    ) {
        self.defaults = defaults
        self.appVersion = appVersion

        let baseDir = appSupportRoot ?? (
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
                .appendingPathComponent("GuoQianDesk", isDirectory: true)
        )
        self.appSupportRoot = baseDir

        let savedTheme = defaults.string(forKey: Keys.themeStyle).flatMap(ThemeStyle.init(rawValue:)) ?? .solarPaper
        self.themeStyle = savedTheme

        let savedOpacity = defaults.object(forKey: Keys.paperOpacity) as? Double ?? 0.88
        self.paperOpacity = min(0.98, max(0.60, savedOpacity))

        let savedPin = defaults.string(forKey: Keys.pinMode).flatMap(WindowPinMode.init(rawValue:)) ?? .desktopWallpaper
        self.pinMode = savedPin

        // 解析单机数据库路径（默认目录或用户自定义目录）
        let customDir = defaults.string(forKey: Keys.customStandaloneDir)
        let standaloneFile: URL
        if let dir = customDir, !dir.isEmpty {
            standaloneFile = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("guoqian_local.sqlite")
        } else {
            standaloneFile = baseDir.appendingPathComponent("standalone/guoqian_local.sqlite")
        }
        self.standaloneDBPath = standaloneFile.path

        let sDB = try! SQLiteDatabase(path: standaloneFile.path)
        self.standaloneRepo = try! LocalTaskRepository(db: sDB, seedStarterDataIfEmpty: true)

        let savedSession = KeychainStore.loadSession()
        self.authSession = savedSession

        let savedMode = defaults.string(forKey: Keys.storageMode).flatMap(StorageMode.init(rawValue:)) ?? .standalone
        let initialMode: StorageMode
        if savedMode == .online, let session = savedSession {
            initialMode = .online
            self.onlineRepo = Self.openOnlineCacheRepo(root: baseDir, session: session)
        } else {
            initialMode = .standalone
            self.onlineRepo = nil
        }
        self.storageMode = initialMode

        let tz = Self.resolveActiveTimeZone(mode: initialMode, session: savedSession)
        let nowParts = TimeZoneHelper.wallParts(of: Date(), in: tz)
        self.todayYMD = nowParts.ymd
        self.selectedDayYMD = nowParts.ymd
        self.viewingYear = nowParts.year
        self.viewingMonth = nowParts.month
        self.almanac = SolarAlmanac.compute(for: nowParts.ymd)

        reloadAllFromActiveRepo()
        configureBackgroundSyncTimer()
        if initialMode == .online {
            Task { await triggerSyncNow() }
        }
    }

    public var activeTimeZone: TimeZone {
        Self.resolveActiveTimeZone(mode: storageMode, session: authSession)
    }

    private static func resolveActiveTimeZone(mode: StorageMode, session: AuthSession?) -> TimeZone {
        if mode == .online, let tzID = session?.user.timezone {
            return TimeZoneHelper.resolve(tzID)
        }
        return TimeZone.current
    }

    private var activeRepo: LocalTaskRepository {
        if storageMode == .online, let oRepo = onlineRepo {
            return oRepo
        }
        return standaloneRepo
    }

    private static func openOnlineCacheRepo(root: URL, session: AuthSession) -> LocalTaskRepository? {
        let safeHost = session.origin
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "[^a-zA-Z0-9._-]", with: "_", options: .regularExpression)
        let cacheURL = root
            .appendingPathComponent("accounts", isDirectory: true)
            .appendingPathComponent("\(safeHost)_u\(session.user.id)", isDirectory: true)
            .appendingPathComponent("cache.sqlite")
        guard let db = try? SQLiteDatabase(path: cacheURL.path) else { return nil }
        return try? LocalTaskRepository(db: db, seedStarterDataIfEmpty: false)
    }

    // MARK: - 界面数据重算与筛选

    public func reloadAllFromActiveRepo() {
        let tz = activeTimeZone
        let curParts = TimeZoneHelper.wallParts(of: Date(), in: tz)
        if todayYMD != curParts.ymd {
            let wasViewingOldToday = (selectedDayYMD == todayYMD)
            todayYMD = curParts.ymd
            if wasViewingOldToday {
                selectedDayYMD = curParts.ymd
            }
        }
        almanac = SolarAlmanac.compute(for: selectedDayYMD)

        let repo = activeRepo
        lists = (try? repo.fetchLists(todayYMD: todayYMD, in: tz)) ?? []
        tags = (try? repo.fetchTags()) ?? []
        todayTasks = (try? repo.fetchTodayTasks(todayYMD: todayYMD, in: tz)) ?? []
        selectedDayTasks = (try? repo.fetchTasksForDay(selectedDayYMD, todayYMD: todayYMD, in: tz)) ?? []

        var subMap: [Int: [TaskItem]] = [:]
        for task in selectedDayTasks where task.subtasks.total > 0 || expandedSubtaskParentIDs.contains(task.id) {
            subMap[task.id] = (try? repo.fetchSubtasks(parentID: task.id)) ?? []
        }
        subtasksByParent = subMap

        if let (days, map) = try? repo.buildMonthSummaries(year: viewingYear, month: viewingMonth, todayYMD: todayYMD, in: tz) {
            monthGridDays = days
            monthSummaries = map
        }

        pendingOutboxCount = (try? repo.loadOutbox().count) ?? 0
        if storageMode == .standalone {
            lastSyncText = "单机本地 · 实时保存"
        }
    }

    public var filteredTasksForDisplay: [TaskItem] {
        let tz = activeTimeZone
        return selectedDayTasks.filter { task in
            switch basketFilter {
            case .all:
                return true
            case .fruit(let fk):
                if fk == .lemon {
                    if task.status == .pending,
                       let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz),
                       effYMD < todayYMD {
                        return true
                    }
                    return task.list?.kind == .lemon
                }
                return task.list?.kind.fruit == fk
            case .customList(let lid):
                return task.list_id == lid
            }
        }
    }

    /// 供「磨砂果袋悬停扇形探卡」读取指定果篮的前 3 条待办预览
    public func previewTasks(for fruit: FruitKind, limit: Int = 3) -> [TaskItem] {
        let tz = activeTimeZone
        let all = (try? activeRepo.fetchAllActiveTasks()) ?? []
        return Array(
            all.filter { t in
                guard t.parent_id == nil, t.status == .pending else { return false }
                if fruit == .lemon {
                    if let effYMD = TimeZoneHelper.ymd(of: t.effectiveISO, in: tz), effYMD < todayYMD {
                        return true
                    }
                    return t.list?.kind == .lemon
                }
                return t.list?.kind.fruit == fruit
            }
            .prefix(limit)
        )
    }

    /// 菜单栏顶部紧凑摘要文字（如 `2/5` 或专注剩余时间 `18:42`）
    public var menuBarStatusTitle: String {
        if isFocusLocked {
            let mm = focusRemainingSeconds / 60
            let ss = focusRemainingSeconds % 60
            return String(format: "%02d:%02d", mm, ss)
        }
        let done = todayTasks.filter { $0.status == .done && !arrivingKeys.contains("t-\($0.id)") }.count
        return "\(done)/\(todayTasks.count)"
    }

    // MARK: - 日历导航

    public func selectDay(_ ymd: String) {
        selectedDayYMD = ymd
        if let (y, m, _) = TimeZoneHelper.parseYMD(ymd) {
            if y != viewingYear || m != viewingMonth {
                viewingYear = y
                viewingMonth = m
            }
        }
        reloadAllFromActiveRepo()
    }

    public func jumpToToday() {
        let tz = activeTimeZone
        let p = TimeZoneHelper.wallParts(of: Date(), in: tz)
        viewingYear = p.year
        viewingMonth = p.month
        selectedDayYMD = p.ymd
        reloadAllFromActiveRepo()
    }

    public func shiftMonth(by delta: Int) {
        var total = viewingYear * 12 + (viewingMonth - 1) + delta
        if total < 2000 * 12 { total = 2000 * 12 }
        let ny = total / 12
        let nm = (total % 12) + 1
        viewingYear = ny
        viewingMonth = nm
        reloadAllFromActiveRepo()
    }

    /// 当前选中日所在周（周一至周日）的 7 个日期，供紧凑态 7 日迷你周历带渲染
    public var currentWeekDays: [String] {
        guard let curDays = TimeZoneHelper.daysFromYMD(selectedDayYMD) else { return [] }
        let dow0Sun = TimeZoneHelper.weekday0Sun(forDays: curDays)
        let monday = curDays - ((dow0Sun + 6) % 7)
        return (0..<7).map { TimeZoneHelper.ymdFromDays(monday + $0) }
    }

    // MARK: - 任务交互动作（单机直落库 / 联机乐观落库 + 入队 Outbox）

    @discardableResult
    public func quickAdd(rawInput: String, defaultFruit: FruitKind? = nil) -> TaskItem? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let tz = activeTimeZone
        let parsed = QuickCaptureParser.parse(raw: trimmed, lists: lists, tags: tags, in: tz)

        var chosenListID = parsed.listId
        if chosenListID == nil, let df = defaultFruit {
            chosenListID = lists.first(where: { $0.kind.fruit == df })?.id
        }
        if chosenListID == nil, case .fruit(let fk) = basketFilter, fk != .lemon {
            chosenListID = lists.first(where: { $0.kind.fruit == fk })?.id
        }

        // 如果用户正在浏览非今天的某一天且输入里没带任何日期，默认计划到当前选中的那一天
        var planISO = parsed.planISO
        if planISO == nil && parsed.dueISO == nil && selectedDayYMD != todayYMD,
           let (y, m, d) = TimeZoneHelper.parseYMD(selectedDayYMD) {
            planISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 9, minute: 0, in: tz))
        }

        let draft = TaskDraft(
            title: parsed.title,
            list_id: chosenListID,
            due_at: parsed.dueISO,
            plan_at: planISO,
            priority: parsed.priority,
            duration_min: parsed.durationMin,
            bucket: parsed.bucket,
            recur: parsed.recur,
            tag_ids: parsed.matchedTagIds.isEmpty ? nil : parsed.matchedTagIds,
            tag_names: parsed.newTagNames.isEmpty ? nil : parsed.newTagNames
        )
        return createTask(draft: draft)
    }

    @discardableResult
    public func createTask(draft: TaskDraft) -> TaskItem? {
        let tz = activeTimeZone
        let repo = activeRepo
        let isOnline = (storageMode == .online && authSession != nil)
        let tempID = isOnline ? "tmp_\(UUID().uuidString.lowercased())" : nil

        guard let created = try? repo.createTask(
            draft: draft,
            in: tz,
            useNegativeTempID: isOnline,
            clientTempID: tempID
        ) else { return nil }

        if isOnline, let tid = tempID {
            var payload: [String: JSONValue] = [
                "title": .string(draft.title),
                "priority": .int(draft.priority),
                "bucket": .string((draft.bucket ?? .active).rawValue)
            ]
            if let notes = draft.notes, !notes.isEmpty { payload["notes"] = .string(notes) }
            if let lid = draft.list_id, lid > 0 { payload["list_id"] = .int(lid) }
            if let pid = draft.parent_id {
                if pid > 0 {
                    payload["parent_id"] = .int(pid)
                } else if let pTask = try? repo.fetchTask(byID: pid), let pTemp = pTask.clientTempID {
                    payload["parent_id"] = .string(pTemp)
                }
            }
            if let due = created.due_at { payload["due_at"] = .string(due) }
            if let plan = created.plan_at { payload["plan_at"] = .string(plan) }
            if let rem = created.reminder_at { payload["reminder_at"] = .string(rem) }
            if let dur = created.duration_min { payload["duration_min"] = .int(dur) }
            if var r = created.recur {
                r.anchor = nil
                payload["recur"] = JSONValue.encodeModel(r)
            }
            if let tIDs = draft.tag_ids, !tIDs.isEmpty {
                payload["tag_ids"] = .array(tIDs.filter { $0 > 0 }.map { .int($0) })
            }
            if let tNames = draft.tag_names, !tNames.isEmpty {
                payload["tag_names"] = .array(tNames.map { .string($0) })
            }

            try? repo.enqueueMutation(MutationItem(op: .taskCreate, temp_id: tid, payload: payload))
            Task { await flushOutboxAndPull() }
        }

        reloadAllFromActiveRepo()
        return created
    }

    public func toggleComplete(_ task: TaskItem) {
        // 未来的循环虚拟实例禁止提前勾选（严格遵守 `AGENTS.md`）
        if task.virtualOccurrence { return }

        if task.status == .done {
            undoComplete(taskID: task.id, restoreDueAt: nil, completionRowID: nil)
            return
        }

        let tz = activeTimeZone
        let repo = activeRepo
        guard let outcome = try? repo.completeTask(id: task.id, in: tz) else { return }

        // 触发飞果入签抛物线动画（在途期间签尾槽位先占位，380ms 落地那一刻才点亮计数）
        let key = "t-\(task.id)"
        arrivingKeys.insert(key)
        activeFlight = FlyingFruitEvent(
            id: UUID().uuidString,
            taskKey: key,
            fruit: task.fruitKind,
            colorHex: task.list?.color
        )

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已点亮「\(task.title)」",
            kind: .completed(taskID: task.id, prevDueAt: outcome.previousDueAt, completionRowID: outcome.completionRowID),
            createdAt: Date()
        ))

        if storageMode == .online && authSession != nil {
            let ref = targetRef(for: task)
            var payload: [String: JSONValue] = [:]
            if task.recur != nil, let occ = outcome.previousDueAt {
                payload["occurrence"] = .string(occ)
            }
            try? repo.enqueueMutation(MutationItem(op: .taskComplete, target_id: ref, payload: payload))
            Task { await flushOutboxAndPull() }
        }

        reloadAllFromActiveRepo()

        // 检查今日是否全部清零，触发「今日收签」朱印彩蛋
        let remainingPending = todayTasks.filter { $0.status == .pending }.count
        if remainingPending == 0 && !todayTasks.isEmpty {
            celebrationSealVisible = true
            Task {
                try? await Task.sleep(nanoseconds: 2_400_000_000)
                self.celebrationSealVisible = false
            }
        }

        Task {
            try? await Task.sleep(nanoseconds: 420_000_000)
            self.arrivingKeys.remove(key)
            if self.activeFlight?.taskKey == key {
                self.activeFlight = nil
            }
        }
    }

    public func updateTask(
        _ task: TaskItem,
        title: String? = nil,
        notes: String? = nil,
        listID: Int?? = nil,
        priority: Int? = nil,
        planAt: String?? = nil,
        dueAt: String?? = nil,
        reminderAt: String?? = nil
    ) {
        let repo = activeRepo
        let patch = LocalTaskRepository.TaskPatch(
            title: title,
            notes: notes,
            list_id: listID,
            priority: priority,
            due_at: dueAt,
            plan_at: planAt,
            reminder_at: reminderAt
        )
        guard let updated = try? repo.updateTask(id: task.id, patch: patch) else { return }

        if storageMode == .online && authSession != nil {
            // 注意：`offlineTaskPatch` 使用 `.strict()` 且不含 `notes`
            var payload: [String: JSONValue] = [:]
            if let t = title { payload["title"] = .string(t) }
            if let lidOpt = listID {
                payload["list_id"] = lidOpt.map { .int($0) } ?? .null
            }
            if let p = priority { payload["priority"] = .int(p) }
            if let dOpt = dueAt {
                payload["due_at"] = dOpt.map { .string($0) } ?? .null
            }
            if let plOpt = planAt {
                payload["plan_at"] = plOpt.map { .string($0) } ?? .null
            }
            if let rOpt = reminderAt {
                payload["reminder_at"] = rOpt.map { .string($0) } ?? .null
            }
            if !payload.isEmpty {
                try? repo.enqueueMutation(MutationItem(op: .taskUpdate, target_id: targetRef(for: updated), payload: payload))
                Task { await flushOutboxAndPull() }
            }
        }
        reloadAllFromActiveRepo()
    }

    public func rescheduleTask(_ task: TaskItem, dayOffsetFromToday: Int) {
        let tz = activeTimeZone
        let targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: dayOffsetFromToday)
        guard let (y, m, d) = TimeZoneHelper.parseYMD(targetYMD) else { return }
        // 保留原有时刻（无时刻则默认 09:00）
        var hh = 9, mm = 0
        if let curISO = task.effectiveISO, let dt = TimeZoneHelper.parseISO(curISO, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            hh = wp.hour
            mm = wp.minute
        }
        let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
        if task.due_at != nil {
            updateTask(task, dueAt: .some(nextISO))
        } else {
            updateTask(task, planAt: .some(nextISO))
        }
    }

    public func deleteTaskWithEraser(_ task: TaskItem) {
        let repo = activeRepo
        guard let stamp = try? repo.softDeleteTask(id: task.id) else { return }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已抹去「\(task.title)」",
            kind: .softDeleted(taskIDs: [task.id], deletedStamp: stamp),
            createdAt: Date()
        ))

        if storageMode == .online && authSession != nil {
            try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: targetRef(for: task)))
            Task { await flushOutboxAndPull() }
        }
        reloadAllFromActiveRepo()
    }

    public func sweepCompletedTodayWithEraser() {
        let repo = activeRepo
        let tz = activeTimeZone
        let toDelete = todayTasks.filter { $0.status == .done }
        guard !toDelete.isEmpty,
              let (ids, stamp) = try? repo.softDeleteCompletedToday(todayYMD: todayYMD, in: tz),
              !ids.isEmpty else { return }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已擦净今日 \(ids.count) 项已完成",
            kind: .softDeleted(taskIDs: ids, deletedStamp: stamp),
            createdAt: Date()
        ))

        if storageMode == .online && authSession != nil {
            for item in toDelete {
                try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: targetRef(for: item)))
            }
            Task { await flushOutboxAndPull() }
        }
        reloadAllFromActiveRepo()
    }

    public func performUndo(_ ticket: UndoTicket) {
        undoStack.removeAll { $0.id == ticket.id }
        let repo = activeRepo
        switch ticket.kind {
        case .completed(let taskID, let prevDueAt, let completionRowID):
            undoComplete(taskID: taskID, restoreDueAt: prevDueAt, completionRowID: completionRowID)
        case .softDeleted(let taskIDs, let stamp):
            for tid in taskIDs {
                try? repo.restoreSoftDeletedTask(id: tid, deletedStamp: stamp)
            }
            reloadAllFromActiveRepo()
        }
    }

    public func dismissUndo(_ ticketID: String) {
        undoStack.removeAll { $0.id == ticketID }
    }

    private func undoComplete(taskID: Int, restoreDueAt: String?, completionRowID: Int?) {
        let repo = activeRepo
        let existing = try? repo.fetchTask(byID: taskID)
        _ = try? repo.uncompleteTask(id: taskID, restoreDueAt: restoreDueAt, completionRowID: completionRowID)

        if storageMode == .online && authSession != nil, let item = existing {
            var payload: [String: JSONValue] = [:]
            if let cAt = item.completed_at {
                payload["completed_at"] = .string(cAt)
            }
            try? repo.enqueueMutation(MutationItem(op: .taskUncomplete, target_id: targetRef(for: item), payload: payload))
            Task { await flushOutboxAndPull() }
        }
        reloadAllFromActiveRepo()
    }

    private func pushUndoTicket(_ ticket: UndoTicket) {
        undoStack.insert(ticket, at: 0)
        if undoStack.count > 3 {
            undoStack = Array(undoStack.prefix(3))
        }
    }

    private func targetRef(for task: TaskItem) -> TargetRef {
        if task.id > 0 {
            return .id(task.id)
        }
        return .temp(task.clientTempID ?? "tmp_\(abs(task.id))")
    }

    // MARK: - 拉链番茄专注封签舱

    public func toggleFocusZipper(locked: Bool, taskTitle: String? = nil) {
        isFocusLocked = locked
        focusTimer?.invalidate()
        focusTimer = nil

        if locked {
            if let title = taskTitle {
                focusBoundTaskTitle = title
            }
            focusRemainingSeconds = max(60, focusDurationMinutes * 60)
            focusTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self = self, self.isFocusLocked else { return }
                    if self.focusRemainingSeconds > 1 {
                        self.focusRemainingSeconds -= 1
                    } else {
                        self.focusRemainingSeconds = 0
                        self.isFocusLocked = false
                        self.focusTimer?.invalidate()
                        self.focusTimer = nil
                        self.celebrationSealVisible = true
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        self.celebrationSealVisible = false
                    }
                }
            }
        }
    }

    // MARK: - 单机自定义存储路径与 JSON 备份

    public func switchStorageMode(_ nextMode: StorageMode) {
        if nextMode == .online && authSession == nil {
            // 尚未登录远端账号时停留在单机，由设置面板引导填写服务地址登录
            return
        }
        resetTransientUIState()
        storageMode = nextMode
        defaults.set(nextMode.rawValue, forKey: Keys.storageMode)
        reloadAllFromActiveRepo()
        if nextMode == .online {
            Task { await triggerSyncNow() }
        }
    }

    public func changeStandaloneDirectory(to newFolderURL: URL, copyCurrentData: Bool) throws {
        try FileManager.default.createDirectory(at: newFolderURL, withIntermediateDirectories: true)
        let targetDBFile = newFolderURL.appendingPathComponent("guoqian_local.sqlite")

        if copyCurrentData && targetDBFile.path != standaloneDBPath {
            let snapshot = try standaloneRepo.exportSnapshot(timezone: TimeZone.current.identifier)
            let newDB = try SQLiteDatabase(path: targetDBFile.path)
            let newRepo = try LocalTaskRepository(db: newDB, seedStarterDataIfEmpty: false)
            try newRepo.importSnapshot(snapshot)
            standaloneRepo.db.close()
            standaloneRepo = newRepo
        } else if targetDBFile.path != standaloneDBPath {
            let newDB = try SQLiteDatabase(path: targetDBFile.path)
            let newRepo = try LocalTaskRepository(db: newDB, seedStarterDataIfEmpty: true)
            standaloneRepo.db.close()
            standaloneRepo = newRepo
        }

        standaloneDBPath = targetDBFile.path
        defaults.set(newFolderURL.path, forKey: Keys.customStandaloneDir)
        reloadAllFromActiveRepo()
    }

    public func exportStandaloneJSON(to fileURL: URL) throws {
        let snap = try activeRepo.exportSnapshot(timezone: activeTimeZone.identifier)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(snap)
        try data.write(to: fileURL, options: .atomic)
    }

    public func importStandaloneJSON(from fileURL: URL) throws {
        let data = try Data(contentsOf: fileURL)
        let snap = try JSONDecoder().decode(StandaloneBackupSnapshot.self, from: data)
        try standaloneRepo.importSnapshot(snap)
        reloadAllFromActiveRepo()
    }

    // MARK: - 联机登录 / 注册 / 增量同步 / 单机一键合并上云

    public func connectOnlineAccount(
        rawOrigin: String,
        allowPrivateHTTP: Bool,
        username: String,
        password: String,
        isRegister: Bool
    ) async throws {
        let cleanOrigin = try GuoQianAPIClient.normalizeOrigin(rawOrigin, allowPrivateHTTP: allowPrivateHTTP)
        let authResp = isRegister
            ? try await apiClient.register(origin: cleanOrigin, username: username, password: password)
            : try await apiClient.login(origin: cleanOrigin, username: username, password: password)

        let newSession = AuthSession(
            origin: cleanOrigin,
            token: authResp.token,
            user: authResp.user,
            allowPrivateHTTP: allowPrivateHTTP
        )
        try KeychainStore.saveSession(newSession)

        resetTransientUIState()
        authSession = newSession
        onlineRepo = Self.openOnlineCacheRepo(root: appSupportRoot, session: newSession)
        storageMode = .online
        defaults.set(StorageMode.online.rawValue, forKey: Keys.storageMode)
        lastKnownRemoteTaskRev = nil
        syncErrorBanner = nil

        reloadAllFromActiveRepo()
        await triggerSyncNow(forceBaselineIfEmpty: true)
    }

    public func logoutOnlineAccount() {
        KeychainStore.deleteSession()
        resetTransientUIState()
        authSession = nil
        onlineRepo?.db.close()
        onlineRepo = nil
        lastKnownRemoteTaskRev = nil
        syncErrorBanner = nil
        storageMode = .standalone
        defaults.set(StorageMode.standalone.rawValue, forKey: Keys.storageMode)
        reloadAllFromActiveRepo()
    }

    /// 严格遵守 `AGENTS.md`：切换账号或退出登录时清空一切跨账号 UI 暂态
    public func resetTransientUIState() {
        undoStack.removeAll()
        arrivingKeys.removeAll()
        activeFlight = nil
        celebrationSealVisible = false
        expandedSubtaskParentIDs.removeAll()
        basketFilter = .all
        if isFocusLocked {
            toggleFocusZipper(locked: false)
        }
        focusBoundTaskTitle = nil
    }

    public func mergeLocalDataToCloud() async throws -> CloudMergeService.MergeReport {
        guard let session = authSession else {
            throw GuoQianAPIClient.APIError(message: "请先登录果签联机账号", status: 401)
        }
        isSyncing = true
        defer { isSyncing = false }
        let report = try await CloudMergeService.mergeStandaloneIntoCloud(
            standaloneRepo: standaloneRepo,
            apiClient: apiClient,
            session: session
        )
        await triggerSyncNow(forceBaselineIfEmpty: true)
        return report
    }

    public func triggerSyncNow(forceBaselineIfEmpty: Bool = false) async {
        guard storageMode == .online, let session = authSession, let repo = onlineRepo else { return }
        if isSyncing { return }
        isSyncing = true
        defer {
            isSyncing = false
            reloadAllFromActiveRepo()
        }

        let usedToken = session.token
        do {
            // 1. 先冲刷本地 Outbox 离线变更队列
            try await drainOutbox(session: session, repo: repo)

            // 2. 读取 workspace/state 校验用户时区与业务版本
            let state = try await apiClient.fetchWorkspaceState(session: session)
            if state.user.timezone != authSession?.user.timezone {
                var updatedSession = session
                updatedSession.user = state.user
                authSession = updatedSession
                try? KeychainStore.saveSession(updatedSession)
            }

            // 3. 增量拉取 /sync/pull（首次或 full_reset 时拉取完整基线）
            let savedEpoch = repo.getMeta("sync_epoch").flatMap(Int.init)
            let savedSeq = repo.getMeta("sync_seq").flatMap(Int.init)

            var curEpoch = savedEpoch
            var curSeq = savedSeq
            var page = 0
            while page < 5 {
                page += 1
                let pull = try await apiClient.syncPull(session: session, epoch: curEpoch, sinceSeq: curSeq)
                curEpoch = pull.epoch
                curSeq = pull.next_seq
                try? repo.setMeta("sync_epoch", value: String(pull.epoch))
                try? repo.setMeta("sync_seq", value: String(pull.next_seq))

                if pull.full_reset || (forceBaselineIfEmpty && savedSeq == nil) {
                    let baseline = try await apiClient.fetchBaseline(session: session)
                    try repo.replaceRemoteBaseline(lists: baseline.lists, tags: baseline.tags, tasks: baseline.tasks)
                    break
                } else {
                    try repo.applyIncrementalDelta(pull)
                    if !pull.has_more { break }
                }
            }

            lastKnownRemoteTaskRev = state.revisions["tasks"]
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            lastSyncText = "已同步 \(fmt.string(from: Date()))"
            syncErrorBanner = nil
        } catch let apiErr as GuoQianAPIClient.APIError {
            // 仅当发起请求时的令牌仍是当前活跃令牌时，才将 401 session_expired 当作会话失效（遵守 `AGENTS.md`）
            if apiErr.isSessionExpired && authSession?.token == usedToken {
                syncErrorBanner = "登录会话已过期，请重新登录"
                logoutOnlineAccount()
            } else {
                syncErrorBanner = apiErr.message
                lastSyncText = "离线缓存运行中（待发 \(pendingOutboxCount) 项）"
            }
        } catch {
            syncErrorBanner = error.localizedDescription
            lastSyncText = "离线缓存运行中"
        }
    }

    private func flushOutboxAndPull() async {
        await triggerSyncNow()
    }

    private func drainOutbox(session: AuthSession, repo: LocalTaskRepository) async throws {
        let rows = try repo.loadOutbox()
        if rows.isEmpty { return }

        var crossIDMap: [String: Int] = [:]
        let batchSize = 50
        var idx = 0
        while idx < rows.count {
            let end = min(rows.count, idx + batchSize)
            let batchItems = rows[idx..<end].map { $0.item.rewritten(with: crossIDMap) }
            let resp = try await apiClient.syncPush(session: session, mutations: batchItems)
            for (k, v) in resp.id_map {
                crossIDMap[k] = v
            }
            var succeeded = Set<String>()
            var errs: [String: String] = [:]
            for res in resp.results {
                if res.ok || res.status == 404 {
                    succeeded.insert(res.mutation_id)
                } else if let e = res.error {
                    errs[res.mutation_id] = e
                }
            }
            try repo.completeOutboxPush(succeededMutationIDs: succeeded, idMap: resp.id_map, errorsByMutationID: errs)
            idx = end
        }
    }

    private func configureBackgroundSyncTimer() {
        syncTimer?.invalidate()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.storageMode == .online, let session = self.authSession else { return }
                if self.pendingOutboxCount > 0 {
                    await self.triggerSyncNow()
                    return
                }
                if let state = try? await self.apiClient.fetchWorkspaceState(session: session) {
                    if state.revisions["tasks"] != self.lastKnownRemoteTaskRev || state.today != self.todayYMD {
                        await self.triggerSyncNow()
                    }
                }
            }
        }
    }
}
