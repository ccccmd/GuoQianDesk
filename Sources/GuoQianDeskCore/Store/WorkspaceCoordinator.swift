import Combine
import Foundation

/// 单机本地模式与联机增量同步模式的统一工作区状态机（桌面贴纸与菜单栏签匣共用同一实例，各自持有独立折笺阶段）。
@MainActor
public final class WorkspaceCoordinator: ObservableObject {
    // MARK: - 主题、驻留与折笺阶段枚举

    public enum ThemeStyle: String, CaseIterable, Codable, Sendable {
        case solarPaper      // 纯净浅白（Atlas 现代极简白）
        case morningGlass    // 雾透冰灰（冷调磨砂浅灰）
        case bambooGrove     // 薄荷微光（清爽低饱和浅绿灰）
        case festiveGilded   // 暖砂微白（柔和中性暖灰白）
        case emberNight      // 曜石暗夜（Lumina 现代极简曜石黑）
        case indigoStarlight // 深空午夜（静谧深空灰蓝夜间）

        public var title: String {
            switch self {
            case .solarPaper: return "温润瓷白"
            case .morningGlass: return "雾透冰青"
            case .bambooGrove: return "茗烟苔青"
            case .festiveGilded: return "暖砂琥珀"
            case .emberNight: return "灯下曜石"
            case .indigoStarlight: return "星夜黛蓝"
            }
        }

        public var shortTitle: String {
            switch self {
            case .solarPaper: return "瓷白"
            case .morningGlass: return "冰青"
            case .bambooGrove: return "苔青"
            case .festiveGilded: return "暖砂"
            case .emberNight: return "曜石"
            case .indigoStarlight: return "黛蓝"
            }
        }

        public var materialSubtitle: String {
            switch self {
            case .solarPaper: return "温润瓷白与朱砂点睛（默认）"
            case .morningGlass: return "清透冰青与霁蓝层次浅色"
            case .bambooGrove: return "柔和茶绿与青玉护眼浅色"
            case .festiveGilded: return "亚麻暖砂与琥珀棕浅色"
            case .emberNight: return "微暖胡桃曜石低眩光深色"
            case .indigoStarlight: return "静谧深空灰蓝星辉夜间"
            }
        }

        public var iconName: String {
            switch self {
            case .solarPaper: return "sun.max.fill"
            case .morningGlass: return "circle.lefthalf.filled"
            case .bambooGrove: return "leaf.fill"
            case .festiveGilded: return "sun.haze.fill"
            case .emberNight: return "moon.fill"
            case .indigoStarlight: return "sparkles"
            }
        }

        public var isDark: Bool {
            self == .emberNight || self == .indigoStarlight
        }
    }

    public enum WindowPinMode: String, CaseIterable, Codable, Sendable {
        case desktopWallpaper // 钉在桌面壁纸层（写代码不挡窗口）
        case floatingTop      // 全局悬浮置顶
        case menuBarOnly      // 仅顶部菜单栏常驻

        public var label: String {
            switch self {
            case .desktopWallpaper: return "固定在桌面"
            case .floatingTop: return "始终置顶"
            case .menuBarOnly: return "仅菜单栏"
            }
        }
    }

    public enum CardStage: String, Equatable, Sendable {
        case edgeRibbon // 26×192 贴边竹签呼吸感应条（高斯波浪放大）
        case focusPill  // 186×38 迷你燃香灵动浮囊
        case compact    // 368×364 紧凑桌面贴纸
        case expanded   // 404×736 展卷全览笺
    }

    public enum AmbientVisualIntensity: String, CaseIterable, Codable, Sendable {
        case full   // 灵动满血（晴窗竹影 + 节气微粒 + 水墨洇染全开）
        case subtle // 静谧微光（仅保留柔和底纹与核心反馈）

        public var label: String {
            switch self {
            case .full: return "丰富光影"
            case .subtle: return "纯净省电"
            }
        }
    }

    public enum CalendarDisplayMode: String, CaseIterable, Codable, Sendable {
        case weekOrMonth      // 7 日周历 / 6×7 月历
        case daylightTimeline // 08:00–22:00 今日时间轴

        public var label: String {
            switch self {
            case .weekOrMonth: return "日历"
            case .daylightTimeline: return "时间轴"
            }
        }
    }

    public enum TaskListDisplayMode: String, CaseIterable, Codable, Sendable {
        case stream         // 经典纵向任务流
        case quadrantMatrix // 科学四象限（重要 × 紧急）2×2 宫格

        public var label: String {
            switch self {
            case .stream: return "列表"
            case .quadrantMatrix: return "四象限"
            }
        }
    }

    public struct TaskMutationSnapshot: Equatable, Sendable {
        public var taskID: Int
        public let prevPlanAt: String?
        public let prevDueAt: String?
        public let prevReminderAt: String?
        public let prevBucket: TaskBucket
        public let prevPriority: Int
        public let prevListID: Int?
        public let prevDurationMin: Int?
        public let prevRecur: RecurRule?
        public var prevPrevID: Int?

        public init(
            taskID: Int,
            prevPlanAt: String?,
            prevDueAt: String?,
            prevReminderAt: String?,
            prevBucket: TaskBucket,
            prevPriority: Int,
            prevListID: Int?,
            prevDurationMin: Int?,
            prevRecur: RecurRule?,
            prevPrevID: Int?
        ) {
            self.taskID = taskID
            self.prevPlanAt = prevPlanAt
            self.prevDueAt = prevDueAt
            self.prevReminderAt = prevReminderAt
            self.prevBucket = prevBucket
            self.prevPriority = prevPriority
            self.prevListID = prevListID
            self.prevDurationMin = prevDurationMin
            self.prevRecur = prevRecur
            self.prevPrevID = prevPrevID
        }
    }

    public enum TriageDecision: String, CaseIterable, Sendable {
        case doToday       // 今日立办
        case deferTomorrow // 顺延明日
        case moveToSomeday // 暂缓搁置
        case completeNow   // 当场划毕
    }

    public struct InkBloomBurst: Identifiable, Equatable, Sendable {
        public let id: String
        public let normX: Double
        public let normY: Double
        public let colorHex: String
        public let createdAt: Date

        public init(id: String = UUID().uuidString, normX: Double, normY: Double, colorHex: String, createdAt: Date = Date()) {
            self.id = id
            self.normX = min(0.98, max(0.02, normX))
            self.normY = min(0.98, max(0.02, normY))
            self.colorHex = colorHex
            self.createdAt = createdAt
        }
    }

    public struct ThemeRevealTransition: Identifiable, Equatable, Sendable {
        public let id: String
        public let previousTheme: ThemeStyle
        public let originNormX: Double
        public let originNormY: Double
        public let startedAt: Date
    }

    public enum BasketFilter: Equatable, Hashable, Sendable {
        case all
        case inbox
        case someday
        case fruit(FruitKind)
        case customList(Int)
    }

    public struct UndoTicket: Identifiable, Equatable, Sendable {
        public enum ActionKind: Equatable, Sendable {
            case completed(taskID: Int, prevDueAt: String?, completionRowID: Int?)
            case softDeleted(taskIDs: [Int], deletedStamp: String, onlineTargets: [TargetRef], detachedSuccessorID: Int? = nil)
            case foldedCompleted(dayYMD: String, previousKeys: Set<String>)
            case rescheduled(taskID: Int, prevPlanAt: String?, prevDueAt: String?, prevReminderAt: String?, prevBucket: TaskBucket)
            case batchCreated(taskIDs: [Int])
            case batchMutated(snapshots: [TaskMutationSnapshot], createdTaskIDs: [Int] = [])

            public func remapped(with idMap: [Int: Int]) -> ActionKind {
                switch self {
                case .completed(let tid, let prevDue, let logID):
                    return .completed(taskID: idMap[tid] ?? tid, prevDueAt: prevDue, completionRowID: logID)
                case .softDeleted(let tids, let stamp, let targets, let detSucc):
                    let mappedIDs = tids.map { idMap[$0] ?? $0 }
                    let mappedSucc = detSucc.map { idMap[$0] ?? $0 }
                    return .softDeleted(taskIDs: mappedIDs, deletedStamp: stamp, onlineTargets: targets, detachedSuccessorID: mappedSucc)
                case .foldedCompleted:
                    return self
                case .rescheduled(let tid, let prevPlan, let prevDue, let prevRem, let prevBucket):
                    return .rescheduled(taskID: idMap[tid] ?? tid, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket)
                case .batchCreated(let tids):
                    return .batchCreated(taskIDs: tids.map { idMap[$0] ?? $0 })
                case .batchMutated(let snaps, let createdIDs):
                    return .batchMutated(
                        snapshots: snaps.map { s in
                            var copy = s
                            copy.taskID = idMap[s.taskID] ?? s.taskID
                            copy.prevPrevID = s.prevPrevID.map { idMap[$0] ?? $0 }
                            return copy
                        },
                        createdTaskIDs: createdIDs.map { idMap[$0] ?? $0 }
                    )
                }
            }
        }

        public let id: String
        public var message: String
        public var kind: ActionKind
        public let createdAt: Date
    }

    public struct FlyingFruitEvent: Identifiable, Equatable, Sendable {
        public let id: String
        public let taskKey: String
        public let fruit: FruitKind?
        public let colorHex: String?
        public let startNormX: Double
        public let startNormY: Double
        public let endNormX: Double
        public let endNormY: Double

        public init(
            id: String,
            taskKey: String,
            fruit: FruitKind?,
            colorHex: String?,
            startNormX: Double = 0.09,
            startNormY: Double = 0.64,
            endNormX: Double = 0.56,
            endNormY: Double = 0.11
        ) {
            self.id = id
            self.taskKey = taskKey
            self.fruit = fruit
            self.colorHex = colorHex
            self.startNormX = min(0.97, max(0.03, startNormX))
            self.startNormY = min(0.97, max(0.03, startNormY))
            self.endNormX = min(0.97, max(0.03, endNormX))
            self.endNormY = min(0.97, max(0.03, endNormY))
        }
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
        didSet {
            defaults.set(pinMode.rawValue, forKey: Keys.pinMode)
            if pinMode != .menuBarOnly {
                lastVisiblePinMode = pinMode
                defaults.set(pinMode.rawValue, forKey: Keys.lastVisiblePinMode)
            }
        }
    }
    /// 用户隐藏桌面贴纸前最后一次使用的桌面层级（`desktopWallpaper` 或 `floatingTop`），唤回桌面时原样恢复
    @Published public private(set) var lastVisiblePinMode: WindowPinMode = .desktopWallpaper
    @Published public var globalHotkeysEnabled: Bool {
        didSet { defaults.set(globalHotkeysEnabled, forKey: Keys.globalHotkeysEnabled) }
    }
    @Published public var ambientVisualIntensity: AmbientVisualIntensity {
        didSet { defaults.set(ambientVisualIntensity.rawValue, forKey: Keys.ambientVisualIntensity) }
    }
    @Published public var calendarDisplayMode: CalendarDisplayMode {
        didSet { defaults.set(calendarDisplayMode.rawValue, forKey: Keys.calendarDisplayMode) }
    }
    @Published public var taskListDisplayMode: TaskListDisplayMode {
        didSet { defaults.set(taskListDisplayMode.rawValue, forKey: Keys.taskListDisplayMode) }
    }
    @Published public var aiConfig: AiProviderConfig {
        didSet {
            if let data = try? JSONEncoder().encode(aiConfig) {
                defaults.set(data, forKey: Keys.aiConfig)
            }
        }
    }

    @Published public var primaryTab: PrimaryWorkspaceTab = .today {
        didSet {
            defaults.set(primaryTab.rawValue, forKey: Keys.primaryTab)
            if primaryTab == .lists {
                ensureAtelierSnapshotsFresh()
            }
        }
    }
    @Published public var scheduleLens: ScheduleLens = .monthSplit {
        didSet { defaults.set(scheduleLens.rawValue, forKey: Keys.scheduleLens) }
    }
    @Published public var isTodayWeekStripCollapsed: Bool = false {
        didSet { defaults.set(isTodayWeekStripCollapsed, forKey: Keys.todayWeekCollapsed) }
    }

    /// 桌面悬浮贴纸与菜单栏弹窗各自独立持有折笺阶段，避免菜单栏切换导致桌面贴纸尺寸错位
    @Published public var desktopStage: CardStage = .compact {
        didSet {
            if desktopStage != .focusPill {
                defaults.set(desktopStage.rawValue, forKey: Keys.desktopStage)
            }
            // 收起为紧凑贴纸时，筛选栏隐藏，自动切回「全部」与「今日」避免部分任务“无提示隐身”
            if desktopStage == .compact {
                if basketFilter != .all { basketFilter = .all }
                if primaryTab != .today { primaryTab = .today }
            }
        }
    }
    @Published public var popoverStage: CardStage = .compact {
        didSet {
            if popoverStage == .compact {
                if basketFilter != .all { basketFilter = .all }
                if primaryTab != .today { primaryTab = .today }
            }
        }
    }
    @Published public var dockedEdgeRaw: String = "right" {
        didSet { defaults.set(dockedEdgeRaw, forKey: Keys.dockedSide) }
    }
    public private(set) var stageBeforeFocusPill: CardStage = .compact
    /// 供 `⌃⌥K` 或菜单跳转定位并高亮目标任务
    @Published public var highlightedTaskID: Int?

    public var cardStage: CardStage {
        get { desktopStage }
        set { desktopStage = newValue }
    }

    @Published public var selectedDayYMD: String
    @Published public var viewingYear: Int
    @Published public var viewingMonth: Int
    @Published public var basketFilter: BasketFilter = .all {
        didSet {
            if case .fruit = basketFilter, oldValue != basketFilter {
                // 默认先展示标准列表，可通过看板切换钮一键开启四果专属看板
                isFruitAtelierActive = false
            }
            if isFruitAtelierActive {
                ensureAtelierSnapshotsFresh()
            }
        }
    }
    /// 选中具体四果清单时是否切换到该果子的「专项看板」视图（默认 `false` 保持标准列表）
    @Published public var isFruitAtelierActive: Bool = false {
        didSet {
            if isFruitAtelierActive {
                ensureAtelierSnapshotsFresh()
            }
        }
    }
    @Published public var expandedSubtaskParentIDs: Set<Int> = []
    @Published public var isShowingFoldedCompleted: Bool = false

    @Published public private(set) var todayYMD: String
    @Published public private(set) var almanac: SolarAlmanac.AlmanacSnapshot?
    @Published public private(set) var lists: [TaskList] = []
    @Published public private(set) var tags: [TaskTag] = []
    @Published public private(set) var todayTasks: [TaskItem] = []
    @Published public private(set) var selectedDayTasks: [TaskItem] = []
    @Published public private(set) var subtasksByParent: [Int: [TaskItem]] = [:]
    @Published public private(set) var monthGridDays: [String] = []
    @Published public private(set) var monthSummaries: [String: LocalTaskRepository.DaySummary] = [:]

    /// 内存预计算果袋预览与当日分篮待办计数（杜绝悬停 60–120Hz 同步查 SQLite，且严守 `全部` == 分项之和）
    @Published public private(set) var previewTasksByFruit: [FruitKind: [TaskItem]] = [:]
    @Published public private(set) var selectedDayPendingByFruit: [FruitKind: Int] = [:]
    @Published public private(set) var selectedDayTotalPendingCount: Int = 0
    @Published public private(set) var inboxPendingCount: Int = 0
    @Published public private(set) var somedayTasks: [TaskItem] = []
    @Published public private(set) var upcomingDayGroups: [(ymd: String, items: [TaskItem])] = []
    @Published public private(set) var trashItems: [LocalTaskRepository.DeletedTrashItem] = []
    @Published public var isTrashSheetOpen: Bool = false
    @Published public private(set) var foldedCompletedCountForSelectedDay: Int = 0
    private var foldedDoneKeysForSelectedDay: Set<String> = []

    // 联机与存储状态
    @Published public private(set) var authSession: AuthSession?
    @Published public private(set) var standaloneDBPath: String
    @Published public private(set) var isSyncing: Bool = false
    @Published public private(set) var pendingOutboxCount: Int = 0
    @Published public private(set) var failedOutboxCount: Int = 0
    @Published public private(set) var failedOutboxFirstError: String?
    @Published public private(set) var lastSyncText: String = "本地存储 · 实时自动保存"
    @Published public private(set) var syncErrorBanner: String?

    // 动效、水墨洇染、24节气藏印、3D清酸台与宋式焚香专注状态
    @Published public private(set) var undoStack: [UndoTicket] = []
    @Published public private(set) var arrivingKeys: Set<String> = []
    @Published public private(set) var activeFlight: FlyingFruitEvent?
    @Published public private(set) var celebrationSealVisible: Bool = false
    @Published public private(set) var inkBlooms: [InkBloomBurst] = []
    @Published public private(set) var activeThemeReveal: ThemeRevealTransition?
    @Published public private(set) var recentlyClearedSubtaskParentID: Int?
    @Published public private(set) var seasonalSeals: [SeasonalSealEngine.StampedTermInfo] = []
    @Published public private(set) var overdueTriageQueue: [TaskItem] = []
    @Published public var isOverdueTriageOpen: Bool = false
    @Published public var isCommandPaletteOpen: Bool = false
    @Published public var isAiComposerOpen: Bool = false
    @Published public var aiComposerSeedText: String = ""
    @Published public var isDailyPlanSheetOpen: Bool = false
    @Published public var isDailyReviewSheetOpen: Bool = false
    @Published public var isCountdownCabinetOpen: Bool = false
    /// 展卷态渐进空间归还：支持将上半部 6×7 月历收拢为紧凑单行周历，把首屏空间归还给四象限或长待办列表
    @Published public var isExpandedCalendarCollapsed: Bool = false
    /// 展卷态未开启专注时默认收拢全宽拉链条，点击「专注」入口或锁定专注时平滑展开黄铜拉链舱
    @Published public var isFocusZipperExpanded: Bool = false
    /// 顶栏竹签下一个待点亮签尾竹节槽在卡片中的归一化坐标（由 `ProgressSkewerView` 实时回写，不触发重绘循环）
    public private(set) var nextSkewerTailSlotNormX: Double = 0.56
    public private(set) var nextSkewerTailSlotNormY: Double = 0.11

    // v2.2.0 倒数日、外部 ICS 日历订阅、准点提醒队列与夕拾复盘状态
    @Published public private(set) var countdowns: [CountdownItem] = []
    @Published public private(set) var pinnedCountdowns: [CountdownItem] = []
    @Published public private(set) var calendarSubscriptions: [CalendarSubscription] = []
    @Published public private(set) var selectedDayIcsEvents: [SubscribedCalendarEvent] = []
    @Published public private(set) var monthIcsEventsByDay: [String: [SubscribedCalendarEvent]] = [:]
    @Published public private(set) var activeReminderAlerts: [TaskItem] = []
    @Published public private(set) var selectedDayReview: DailyReviewRecord?
    public var onReminderFired: ((TaskItem) -> Void)?

    // v2.3.0 四座「果袋专属微工坊」派生快照与拔签盖「收」印仪式状态
    @Published public private(set) var sealedSkewers: [SealedSkewerRecord] = []
    @Published public private(set) var tanghuluChainGroups: [[TaskItem]] = []
    @Published public private(set) var tanghuluProjectTasks: [TaskItem] = []
    @Published public var pendingSealPromptTaskID: Int?
    @Published public private(set) var activeSealCeremonyTitle: String?

    @Published public private(set) var tennisCourtSnapshots: [TennisCourtItemSnapshot] = []
    @Published public private(set) var unruledTennisTasks: [TaskItem] = []
    @Published public private(set) var tennisTodayPendingCount: Int = 0
    @Published public private(set) var tennisTodayReturnedCount: Int = 0
    @Published public private(set) var tennisBestRally: Int = 0
    @Published public var pendingServeRuleTaskID: Int?

    @Published public private(set) var breadBakerySnapshot: BreadBakerySnapshot = BreadBakerySnapshot()
    @Published public private(set) var lemonAciditySnapshot: LemonAciditySnapshot = LemonAciditySnapshot()

    // 可选纪念版仪式、金粉粒子与档案状态
    @Published public private(set) var birthdayProfile: BirthdayEditionProfile = .embeddedGift
    @Published public var isBirthdayCeremonyPresented: Bool = false
    @Published public private(set) var birthdaySparkleBursts: [InkBloomBurst] = []
    private var stageBeforeBirthdayCeremony: CardStage? = nil

    @Published public var isFocusLocked: Bool = false
    @Published public var isIncenseCurtainOpen: Bool = false
    @Published public var focusDurationMinutes: Int = 25 {
        didSet {
            let clamped = min(180, max(1, focusDurationMinutes))
            if focusDurationMinutes != clamped {
                focusDurationMinutes = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.focusDurationMinutes)
            if !isFocusLocked {
                activeFocusSessionMinutes = clamped
                focusRemainingSeconds = clamped * 60
            }
        }
    }
    @Published public private(set) var activeFocusSessionMinutes: Int = 25
    /// 独立 1Hz 番茄计时状态源（每秒倒计时跳变不触发 `WorkspaceCoordinator.objectWillChange` 整树重绘！）
    public let focusSession: FocusSessionStore
    public var focusRemainingSeconds: Int {
        get { focusSession.remainingSeconds }
        set { focusSession.remainingSeconds = newValue }
    }
    @Published public var focusBoundTaskTitle: String?
    @Published public var focusBoundTaskID: Int?

    // MARK: - 内部成员

    public let appVersion: String
    public let editionManifest: EditionManifest
    public let apiClient = GuoQianAPIClient()
    public let aiClient = AiAssistantClient()
    private let defaults: UserDefaults
    private let appSupportRoot: URL
    private var standaloneRepo: LocalTaskRepository
    private var onlineRepo: LocalTaskRepository?
    private var syncTimer: Timer?
    private var reminderTimer: Timer?
    private var focusTimer: Timer?
    private var lastKnownRemoteTaskRev: Int?
    private var lastKnownRemoteCalendarRev: Int?
    private var lastIcsCacheKey: String?
    private var batchReloadSuspensionDepth: Int = 0
    private var needsDeferredReload: Bool = false
    private var needsDeferredOutboxFlush: Bool = false
    private var atelierSnapshotsDirty: Bool = true

    private enum Keys {
        static let storageMode = "gq.desk.storageMode"
        static let customStandaloneDir = "gq.desk.customStandaloneDir"
        static let themeStyle = "gq.desk.themeStyle"
        static let paperOpacity = "gq.desk.paperOpacity"
        static let pinMode = "gq.desk.pinMode"
        static let lastVisiblePinMode = "gq.desk.lastVisiblePinMode"
        static let desktopStage = "gq.desk.desktopStage"
        static let dockedSide = "gq.desk.dockedSide"
        static let windowOriginX = "gq.desk.windowOriginX"
        static let windowOriginY = "gq.desk.windowOriginY"
        static let globalHotkeysEnabled = "gq.desk.globalHotkeysEnabled"
        static let focusDurationMinutes = "gq.desk.focusDurationMinutes"
        static let ambientVisualIntensity = "gq.desk.ambientVisualIntensity"
        static let calendarDisplayMode = "gq.desk.calendarDisplayMode"
        static let taskListDisplayMode = "gq.desk.taskListDisplayMode"
        static let primaryTab = "gq.desk.primaryTab"
        static let scheduleLens = "gq.desk.scheduleLens"
        static let todayWeekCollapsed = "gq.desk.todayWeekCollapsed"
        static let aiConfig = "gq.desk.aiConfig"
        static let birthdayCustomMonth = "gq.birthday.customMonth.v1"
        static let birthdayCustomDay = "gq.birthday.customDay.v1"
        static let birthdayThemeInitialized = "gq.birthday.themeInit.v1"
        static let birthdayRitualsSeeded = "gq.birthday.ritualsSeeded.v1"
        static let birthdayUnsealedOnce = "gq.birthday.unsealedOnce.v1"
        static let birthdayLastAutoPlayedYMD = "gq.birthday.lastAutoPlayedYMD.v1"
    }

    public init(
        appSupportRoot: URL? = nil,
        defaults: UserDefaults = .standard,
        appVersion: String = "2.4.0",
        enableBirthdayEditionBootstrap: Bool = false
    ) {
        self.defaults = defaults
        self.appVersion = appVersion

        let fallbackSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let baseDir = appSupportRoot ?? fallbackSupport.appendingPathComponent("GuoQianDesk", isDirectory: true)
        self.appSupportRoot = baseDir

        let savedTheme = defaults.string(forKey: Keys.themeStyle).flatMap(ThemeStyle.init(rawValue:)) ?? .solarPaper
        self.themeStyle = savedTheme

        let savedOpacity = defaults.object(forKey: Keys.paperOpacity) as? Double ?? 0.88
        self.paperOpacity = min(0.98, max(0.60, savedOpacity))

        let savedPin = defaults.string(forKey: Keys.pinMode).flatMap(WindowPinMode.init(rawValue:)) ?? .desktopWallpaper
        self.pinMode = savedPin
        let savedLastVis = defaults.string(forKey: Keys.lastVisiblePinMode).flatMap(WindowPinMode.init(rawValue:))
        if let lv = savedLastVis, lv != .menuBarOnly {
            self.lastVisiblePinMode = lv
        } else if savedPin != .menuBarOnly {
            self.lastVisiblePinMode = savedPin
        } else {
            self.lastVisiblePinMode = .desktopWallpaper
        }

        if let savedStage = defaults.string(forKey: Keys.desktopStage).flatMap(CardStage.init(rawValue:)),
           savedStage != .focusPill {
            self.desktopStage = savedStage
        }
        if let savedSide = defaults.string(forKey: Keys.dockedSide), (savedSide == "left" || savedSide == "right") {
            self.dockedEdgeRaw = savedSide
        }

        if defaults.object(forKey: Keys.globalHotkeysEnabled) == nil {
            self.globalHotkeysEnabled = true
        } else {
            self.globalHotkeysEnabled = defaults.bool(forKey: Keys.globalHotkeysEnabled)
        }
        let loadedEdition = EditionManifest.loadCurrent(fallbackToBirthdayGift: enableBirthdayEditionBootstrap)
        self.editionManifest = loadedEdition

        let savedFocusMins = (defaults.object(forKey: Keys.focusDurationMinutes) as? Int).map { min(180, max(1, $0)) } ?? 25
        self.focusSession = FocusSessionStore(initialSeconds: savedFocusMins * 60)
        self.focusDurationMinutes = savedFocusMins
        self.activeFocusSessionMinutes = savedFocusMins

        self.ambientVisualIntensity = defaults.string(forKey: Keys.ambientVisualIntensity)
            .flatMap(AmbientVisualIntensity.init(rawValue:)) ?? .full
        self.calendarDisplayMode = defaults.string(forKey: Keys.calendarDisplayMode)
            .flatMap(CalendarDisplayMode.init(rawValue:)) ?? .weekOrMonth
        self.taskListDisplayMode = defaults.string(forKey: Keys.taskListDisplayMode)
            .flatMap(TaskListDisplayMode.init(rawValue:)) ?? .stream
        self.primaryTab = defaults.string(forKey: Keys.primaryTab)
            .flatMap(PrimaryWorkspaceTab.init(rawValue:)) ?? .today
        self.scheduleLens = defaults.string(forKey: Keys.scheduleLens)
            .flatMap(ScheduleLens.init(rawValue:)) ?? .monthSplit
        self.isTodayWeekStripCollapsed = defaults.bool(forKey: Keys.todayWeekCollapsed)
        if let aiData = defaults.data(forKey: Keys.aiConfig),
           let decodedAI = try? JSONDecoder().decode(AiProviderConfig.self, from: aiData) {
            self.aiConfig = decodedAI
        } else {
            self.aiConfig = AiProviderConfig()
        }

        // 安全解析单机数据库路径（绝不使用 `try!`，遇外接盘未挂载或权限受限时自动回退默认目录）
        let defaultStandaloneFile = baseDir.appendingPathComponent("standalone/guoqian_local.sqlite")
        let customDir = defaults.string(forKey: Keys.customStandaloneDir)
        let preferredFile: URL
        if let dir = customDir, !dir.isEmpty {
            preferredFile = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("guoqian_local.sqlite")
        } else {
            preferredFile = defaultStandaloneFile
        }

        let opened = Self.openStandaloneRepositorySafely(
            preferred: preferredFile,
            fallback: defaultStandaloneFile,
            seedStarterData: !enableBirthdayEditionBootstrap
        )
        self.standaloneRepo = opened.repo
        self.standaloneDBPath = opened.actualPath
        let startupBanner = opened.warningMessage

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
        self.syncErrorBanner = startupBanner

        var initialProfile = loadedEdition.birthdayGift ?? BirthdayEditionProfile.embeddedGift
        if enableBirthdayEditionBootstrap || loadedEdition.channel == .giftLocked {
            // 生辰特制版按 EditionManifest 锁定公历 12 月 26 日，清理任何历史自定义残留
            defaults.removeObject(forKey: Keys.birthdayCustomMonth)
            defaults.removeObject(forKey: Keys.birthdayCustomDay)
        } else if let savedM = defaults.object(forKey: Keys.birthdayCustomMonth) as? Int,
                  let savedD = defaults.object(forKey: Keys.birthdayCustomDay) as? Int {
            initialProfile = initialProfile.withMonthDay(month: savedM, day: savedD)
        }
        self.birthdayProfile = initialProfile

        let tz = Self.resolveActiveTimeZone(mode: initialMode, session: savedSession)
        let nowParts = TimeZoneHelper.wallParts(of: Date(), in: tz)
        self.todayYMD = nowParts.ymd
        self.selectedDayYMD = nowParts.ymd
        self.viewingYear = nowParts.year
        self.viewingMonth = nowParts.month
        self.almanac = SolarAlmanac.compute(for: nowParts.ymd)

        if initialMode == .standalone {
            opened.repo.migrateMisassignedFutureLemonTasksIfNeeded(todayYMD: nowParts.ymd, in: tz)
        }

        reloadAllFromActiveRepo()
        if enableBirthdayEditionBootstrap {
            bootstrapBirthdaySpecialEditionIfNeeded()
        }
        configureBackgroundSyncTimer()
        configureReminderTimer()
        if initialMode == .online {
            Task { await triggerSyncNow() }
        }
        if !calendarSubscriptions.isEmpty {
            Task { await refreshCalendarSubscriptions() }
        }
    }

    private static func openStandaloneRepositorySafely(
        preferred: URL,
        fallback: URL,
        seedStarterData: Bool = true
    ) -> (repo: LocalTaskRepository, actualPath: String, warningMessage: String?) {
        if let db = try? SQLiteDatabase(path: preferred.path),
           let repo = try? LocalTaskRepository(db: db, seedStarterDataIfEmpty: seedStarterData) {
            return (repo, preferred.path, nil)
        }
        if preferred.path != fallback.path,
           let db = try? SQLiteDatabase(path: fallback.path),
           let repo = try? LocalTaskRepository(db: db, seedStarterDataIfEmpty: seedStarterData) {
            return (
                repo,
                fallback.path,
                "之前选择的自定义文件夹暂时无法访问，已自动切回默认文件夹"
            )
        }
        // 终极内存兜底，确保应用在极端磁盘故障下也绝不闪退
        let memDB = (try? SQLiteDatabase(path: ":memory:"))
            ?? (try? SQLiteDatabase(path: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gq_emergency.sqlite").path))!
        let memRepo = (try? LocalTaskRepository(db: memDB, seedStarterDataIfEmpty: seedStarterData))!
        return (memRepo, ":memory:", "当前文件夹只读或无法保存数据，请在设置中更换数据保存文件夹")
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

    // MARK: - 界面数据重算与筛选（单一果篮归属口径）

    /// 计算任务在四果篮中的唯一归属：待办且已逾期统一归入 `.lemon`，其余按所属清单果子归属（绝不双计）
    public func effectiveBasketFruit(for task: TaskItem, tz: TimeZone) -> FruitKind? {
        if task.status == .pending,
           let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz),
           effYMD < todayYMD {
            return .lemon
        }
        return task.list?.kind.fruit
    }

    private static func completedRowHideKey(for task: TaskItem) -> String {
        "done:\(task.realTaskID):\(task.completionLogID ?? 0):\(task.completed_at ?? "")"
    }

    private func loadFoldedDoneKeys(for dayYMD: String, repo: LocalTaskRepository) -> Set<String> {
        guard let raw = repo.getMeta("folded_done_\(dayYMD)"),
              let data = raw.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(arr)
    }

    private func saveFoldedDoneKeys(_ keys: Set<String>, for dayYMD: String, repo: LocalTaskRepository) {
        if keys.isEmpty {
            try? repo.setMeta("folded_done_\(dayYMD)", value: nil)
        } else if let data = try? JSONEncoder().encode(Array(keys).sorted()),
                  let json = String(data: data, encoding: .utf8) {
            try? repo.setMeta("folded_done_\(dayYMD)", value: json)
        }
    }

    /// 批量写合并包装器：在批量新建/改期/顺延循环期间暂停中间 `reloadAllFromActiveRepo` 与并发 `flushOutboxAndPull`，循环结束后一次性刷新与同步
    public func performBatchMutations<T>(_ block: () -> T) -> T {
        batchReloadSuspensionDepth += 1
        let result = block()
        batchReloadSuspensionDepth = max(0, batchReloadSuspensionDepth - 1)
        if batchReloadSuspensionDepth == 0 {
            if needsDeferredReload {
                needsDeferredReload = false
                reloadAllFromActiveRepo()
            }
            if needsDeferredOutboxFlush {
                needsDeferredOutboxFlush = false
                Task { await flushOutboxAndPull() }
            }
        }
        return result
    }

    public func ensureAtelierSnapshotsFresh() {
        guard atelierSnapshotsDirty else { return }
        let tz = activeTimeZone
        let repo = activeRepo
        var subMap = subtasksByParent
        recomputeFourFruitAtelierSnapshots(repo: repo, in: tz, subMap: &subMap)
        subtasksByParent = subMap
        atelierSnapshotsDirty = false
    }

    public func reloadAllFromActiveRepo(forceAteliers: Bool = true) {
        if batchReloadSuspensionDepth > 0 {
            needsDeferredReload = true
            return
        }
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
        let fetchedToday = (try? repo.fetchTodayTasks(todayYMD: todayYMD, in: tz)) ?? []
        todayTasks = fetchedToday
        if selectedDayYMD == todayYMD {
            selectedDayTasks = fetchedToday
        } else {
            selectedDayTasks = (try? repo.fetchTasksForDay(selectedDayYMD, todayYMD: todayYMD, in: tz)) ?? []
        }

        let parentIDsNeedingSubs = selectedDayTasks
            .filter { !$0.isSyntheticCompletionRow && ($0.subtasks.total > 0 || expandedSubtaskParentIDs.contains($0.id)) }
            .map(\.id)
        var subMap: [Int: [TaskItem]] = (try? repo.fetchSubtasksMap(parentIDs: parentIDsNeedingSubs)) ?? [:]

        if let (days, map) = try? repo.buildMonthSummaries(year: viewingYear, month: viewingMonth, todayYMD: todayYMD, in: tz) {
            monthGridDays = days
            monthSummaries = map
        }

        // 预计算选中日的四果待办计数、收集箱待办数与悬停扇形探卡预览
        let pendingOnDay = selectedDayTasks.filter { $0.status == .pending }
        selectedDayTotalPendingCount = pendingOnDay.count
        inboxPendingCount = pendingOnDay.filter {
            $0.list_id == nil && effectiveBasketFruit(for: $0, tz: tz) != .lemon
        }.count
        var countsMap: [FruitKind: Int] = [:]
        var previewsMap: [FruitKind: [TaskItem]] = [:]
        for fk in FruitKind.allCases {
            let matched = pendingOnDay.filter { effectiveBasketFruit(for: $0, tz: tz) == fk }
            countsMap[fk] = matched.count
            previewsMap[fk] = Array(matched.prefix(3))
        }
        selectedDayPendingByFruit = countsMap
        previewTasksByFruit = previewsMap

        // 同步刷新暂缓阁（Someday）、近期 14 天日程分组与回收站快照
        somedayTasks = (try? repo.fetchSomedayTasks()) ?? []
        upcomingDayGroups = (try? repo.fetchUpcomingDayGroups(todayYMD: todayYMD, daysAhead: 14, in: tz)) ?? []
        trashItems = (try? repo.fetchDeletedTrashTasks(limit: 50)) ?? []

        // 统计选中日已被收纳折叠的已完成数
        let foldedKeys = loadFoldedDoneKeys(for: selectedDayYMD, repo: repo)
        foldedDoneKeysForSelectedDay = foldedKeys
        foldedCompletedCountForSelectedDay = selectedDayTasks.filter {
            $0.status == .done && foldedKeys.contains(Self.completedRowHideKey(for: $0))
        }.count

        // 预计算二十四节气藏印解锁态与非循环逾期队列（均已升级为纯索引投影查询）
        let dailySummaries = (try? repo.fetchDailyCompletionSummaries(in: tz)) ?? []
        seasonalSeals = SeasonalSealEngine.computeSeals(from: dailySummaries)
        overdueTriageQueue = (try? repo.fetchOverduePendingTasks(todayYMD: todayYMD, in: tz)) ?? []
        if overdueTriageQueue.isEmpty && isOverdueTriageOpen {
            isOverdueTriageOpen = false
        }

        if forceAteliers || primaryTab == .lists || isFruitAtelierActive {
            recomputeFourFruitAtelierSnapshots(repo: repo, in: tz, subMap: &subMap)
            atelierSnapshotsDirty = false
        } else {
            atelierSnapshotsDirty = true
        }
        subtasksByParent = subMap

        // v2.2.0 同步刷新吉日倒数签、外部 ICS 日历订阅事件与当日复盘记录
        countdowns = (try? repo.fetchCountdowns()) ?? []
        let allPinned = countdowns.filter(\.is_pinned).sorted { lhs, rhs in
            let lb = isRecipientBirthdayCountdown(lhs)
            let rb = isRecipientBirthdayCountdown(rhs)
            if lb != rb { return lb }
            return lhs.id < rhs.id
        }
        pinnedCountdowns = Array(allPinned.prefix(2))
        calendarSubscriptions = (try? repo.fetchCalendarSubscriptions()) ?? []
        recomputeSubscribedCalendarEvents(in: tz)
        selectedDayReview = try? repo.fetchDailyReview(for: selectedDayYMD)

        pendingOutboxCount = (try? repo.loadOutbox(includePermanentErrors: false).count) ?? 0
        let permFailed = (try? repo.loadPermanentErrorOutbox()) ?? []
        failedOutboxCount = permFailed.count
        failedOutboxFirstError = permFailed.first?.lastError

        if storageMode == .standalone {
            lastSyncText = "本地存储 · 实时自动保存"
        }
    }

    public var filteredTasksForDisplay: [TaskItem] {
        if basketFilter == .someday {
            return somedayTasks
        }
        let tz = activeTimeZone
        return selectedDayTasks.filter { task in
            if task.status == .done && !isShowingFoldedCompleted && foldedDoneKeysForSelectedDay.contains(Self.completedRowHideKey(for: task)) {
                return false
            }
            switch basketFilter {
            case .all:
                return true
            case .inbox:
                return task.list_id == nil && effectiveBasketFruit(for: task, tz: tz) != .lemon
            case .someday:
                return task.bucket == .someday
            case .fruit(let fk):
                return effectiveBasketFruit(for: task, tz: tz) == fk
            case .customList(let lid):
                return task.list_id == lid
            }
        }
    }

    /// 供「磨砂果袋悬停扇形探卡」O(1) 读取内存中预计算的待办预览（零 SQLite 同步阻塞）
    public func previewTasks(for fruit: FruitKind, limit: Int = 3) -> [TaskItem] {
        Array((previewTasksByFruit[fruit] ?? []).prefix(limit))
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
        isShowingFoldedCompleted = false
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
        isShowingFoldedCompleted = false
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

    /// 速记框结构化显式覆盖项（避免字符串拼接在正文包含邮箱 `@` 或感叹号 `!` 时静默丢弃用户点选的清单与优先级）
    public struct QuickCaptureOverrides: Equatable, Sendable {
        public enum ExplicitListSelection: Equatable, Sendable {
            case inbox
            case listID(Int)
        }

        public var explicitDateYMD: String?
        public var explicitListSelection: ExplicitListSelection?
        public var explicitPriority: Int?

        public init(
            explicitDateYMD: String? = nil,
            explicitListSelection: ExplicitListSelection? = nil,
            explicitPriority: Int? = nil
        ) {
            self.explicitDateYMD = explicitDateYMD
            self.explicitListSelection = explicitListSelection
            self.explicitPriority = explicitPriority
        }

        public var isEmpty: Bool {
            explicitDateYMD == nil && explicitListSelection == nil && explicitPriority == nil
        }
    }

    public enum BatchTaskAction: Equatable, Sendable {
        case complete
        case moveList(Int?)
        case reschedule(targetYMD: String, label: String)
        case delete
    }

    /// 按工作区账号时区计算距离 `baseYMD`（默认 `todayYMD`）的下一个周一（若今天是周一则返回下周一 +7 天，1:1 对齐服务端 `下周一` 语义）
    public func nextMondayOffsetDays(from baseYMD: String? = nil) -> Int {
        let anchor = baseYMD ?? todayYMD
        let dow = TimeZoneHelper.weekday0Sun(forYMD: anchor) // 0=周日, 1=周一 ... 6=周六
        return dow == 0 ? 1 : (8 - dow)
    }

    public func nextMondayYMD(from baseYMD: String? = nil) -> String {
        let anchor = baseYMD ?? todayYMD
        return TimeZoneHelper.shiftYMD(anchor, days: nextMondayOffsetDays(from: anchor))
    }

    @discardableResult
    public func quickAdd(
        rawInput: String,
        defaultFruit: FruitKind? = nil,
        overrides: QuickCaptureOverrides? = nil
    ) -> TaskItem? {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let tz = activeTimeZone
        let parsed = QuickCaptureParser.parse(
            raw: trimmed,
            lists: lists,
            tags: tags,
            in: tz,
            contextDayYMD: overrides?.explicitDateYMD
        )

        var chosenListID = parsed.listId
        if let explicitSel = overrides?.explicitListSelection {
            switch explicitSel {
            case .inbox:
                chosenListID = nil
            case .listID(let lid):
                if lists.first(where: { $0.id == lid })?.kind != .lemon {
                    chosenListID = lid
                }
            }
        } else {
            if chosenListID == nil, let df = defaultFruit {
                chosenListID = lists.first(where: { $0.kind.fruit == df })?.id
            }
            if chosenListID == nil {
                switch basketFilter {
                case .fruit(let fk) where fk != .lemon:
                    chosenListID = lists.first(where: { $0.kind.fruit == fk })?.id
                case .customList(let lid):
                    chosenListID = lid
                default:
                    break
                }
            }
        }

        var planISO = parsed.planISO
        var dueISO = parsed.dueISO
        var reminderISO = parsed.reminderISO
        if let explicitYMD = overrides?.explicitDateYMD,
           let (ey, em, ed) = TimeZoneHelper.parseYMD(explicitYMD) {
            if planISO == nil && dueISO == nil {
                planISO = TimeZoneHelper.formatISO(
                    TimeZoneHelper.instant(year: ey, month: em, day: ed, hour: 9, minute: 0, in: tz)
                )
            } else if let existingPlan = planISO,
                      let dt = TimeZoneHelper.parseISO(existingPlan, defaultTimeZone: tz) {
                let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
                if wp.ymd == todayYMD && explicitYMD != todayYMD {
                    let shifted = TimeZoneHelper.formatISO(
                        TimeZoneHelper.instant(year: ey, month: em, day: ed, hour: wp.hour, minute: wp.minute, in: tz)
                    )
                    planISO = shifted
                    if dueISO == existingPlan {
                        dueISO = shifted
                    }
                    if let oldRem = reminderISO,
                       let remDt = TimeZoneHelper.parseISO(oldRem, defaultTimeZone: tz),
                       let newPlanDt = TimeZoneHelper.parseISO(shifted, defaultTimeZone: tz) {
                        let delta = newPlanDt.timeIntervalSince(dt)
                        reminderISO = TimeZoneHelper.formatISO(remDt.addingTimeInterval(delta))
                    }
                }
            }
        } else if parsed.bucket != .someday && planISO == nil && dueISO == nil && selectedDayYMD != todayYMD,
                  let (y, m, d) = TimeZoneHelper.parseYMD(selectedDayYMD) {
            planISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 9, minute: 0, in: tz))
        }

        var effectiveRecur = parsed.recur
        if effectiveRecur != nil, let anchorISO = dueISO ?? planISO {
            dueISO = anchorISO
            effectiveRecur = RecurrenceEngine.withAnchor(effectiveRecur!, dueISO: anchorISO)
            let curKind = chosenListID.flatMap { id in lists.first(where: { $0.id == id })?.kind }
            if curKind == nil || curKind == .bread {
                chosenListID = lists.first(where: { $0.kind == .tennis })?.id ?? chosenListID
            }
        }

        let effectivePriority: Int = {
            if let ep = overrides?.explicitPriority {
                return max(parsed.priority, ep)
            }
            return parsed.priority
        }()

        let effectiveBucket: TaskBucket = (effectiveRecur != nil || dueISO != nil || planISO != nil)
            ? .active
            : parsed.bucket

        let cleanTitle = parsed.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = TaskDraft(
            title: cleanTitle.isEmpty ? trimmed : cleanTitle,
            list_id: chosenListID,
            due_at: dueISO,
            plan_at: planISO,
            reminder_at: reminderISO,
            remind_offset_min: parsed.remindOffsetMin,
            priority: effectivePriority,
            duration_min: parsed.durationMin,
            bucket: effectiveBucket,
            recur: effectiveRecur,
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
            let safeBucket: TaskBucket = (created.recur != nil || created.due_at != nil || created.plan_at != nil)
                ? .active
                : (draft.bucket ?? .active)
            var payload: [String: JSONValue] = [
                "title": .string(draft.title),
                "priority": .int(draft.priority),
                "bucket": .string(safeBucket.rawValue)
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
            if let prevID = created.prev_id {
                if prevID > 0 {
                    payload["prev_id"] = .int(prevID)
                } else if let prevTask = try? repo.fetchTask(byID: prevID), let prevTemp = prevTask.clientTempID {
                    payload["prev_id"] = .string(prevTemp)
                }
            }
            if let due = created.due_at { payload["due_at"] = .string(due) }
            if let plan = created.plan_at { payload["plan_at"] = .string(plan) }
            if let rem = created.reminder_at { payload["reminder_at"] = .string(rem) }
            if let rOff = created.remind_offset_min { payload["remind_offset_min"] = .int(rOff) }
            if let dur = created.duration_min { payload["duration_min"] = .int(dur) }
            if var r = created.recur {
                r.anchor = nil
                payload["recur"] = JSONValue.encodeModel(r)
            }
            if let tIDs = draft.tag_ids, !tIDs.isEmpty {
                let positiveTagIDs = tIDs.filter { $0 > 0 }
                if !positiveTagIDs.isEmpty {
                    payload["tag_ids"] = .array(positiveTagIDs.map { .int($0) })
                }
            }
            if let tNames = draft.tag_names, !tNames.isEmpty {
                payload["tag_names"] = .array(tNames.map { .string($0) })
            }

            try? repo.enqueueMutation(MutationItem(op: .taskCreate, temp_id: tid, payload: payload))
            if batchReloadSuspensionDepth > 0 {
                needsDeferredOutboxFlush = true
            } else {
                Task { await flushOutboxAndPull() }
            }
        }

        reloadAllFromActiveRepo()
        return created
    }

    public func updateNextSkewerTailSlotNorm(x: Double, y: Double) {
        guard x.isFinite && y.isFinite else { return }
        nextSkewerTailSlotNormX = min(0.95, max(0.12, x))
        nextSkewerTailSlotNormY = min(0.45, max(0.04, y))
    }

    public func toggleComplete(_ task: TaskItem, sourceNormX: Double? = nil, sourceNormY: Double? = nil) {
        // 未来的循环虚拟实例禁止提前勾选（严格遵守 `AGENTS.md`）
        if task.virtualOccurrence { return }

        if task.status == .done {
            undoComplete(
                taskID: task.realTaskID,
                restoreDueAt: task.isSyntheticCompletionRow ? task.due_at : nil,
                completionRowID: task.completionLogID
            )
            return
        }

        let tz = activeTimeZone
        let repo = activeRepo
        guard let outcome = try? repo.completeTask(id: task.realTaskID, in: tz) else { return }

        // 若该子任务完成恰好令父任务整串全满，触发竖竹签上提 -5px + 签尖盖下「收」字微印，并亮出糖葫芦「拔签收印」引导
        if outcome.allSubtasksJustCleared, let pid = task.parent_id {
            recentlyClearedSubtaskParentID = pid
            if let parentTask = try? repo.fetchTask(byID: pid), parentTask.status == .pending {
                pendingSealPromptTaskID = pid
            }
            Task {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                if self.recentlyClearedSubtaskParentID == pid {
                    self.recentlyClearedSubtaskParentID = nil
                }
            }
        }
        if task.parent_id == nil && pendingSealPromptTaskID == task.realTaskID {
            pendingSealPromptTaskID = nil
        }

        // 仅顶层主任务触发飞果入签抛物线动画（从真实勾选钮坐标飞向竹签下一空槽坐标，落地那一刻点亮计数）
        let key = "t-\(task.realTaskID)"
        let burstStartX = sourceNormX ?? 0.09
        let burstStartY = sourceNormY ?? 0.64
        triggerBirthdaySparkleBurst(
            normX: burstStartX,
            normY: burstStartY,
            colorHex: task.fruitKind?.defaultColorHex ?? "#D49B38"
        )
        if task.parent_id == nil {
            arrivingKeys.insert(key)
            activeFlight = FlyingFruitEvent(
                id: UUID().uuidString,
                taskKey: key,
                fruit: task.fruitKind,
                colorHex: task.list?.color,
                startNormX: burstStartX,
                startNormY: burstStartY,
                endNormX: nextSkewerTailSlotNormX,
                endNormY: nextSkewerTailSlotNormY
            )
            let landX = nextSkewerTailSlotNormX
            let landY = nextSkewerTailSlotNormY
            let landHex = task.fruitKind?.defaultColorHex ?? "#F3CF7A"
            Task {
                try? await Task.sleep(nanoseconds: 310_000_000)
                self.triggerBirthdaySparkleBurst(normX: landX, normY: landY, colorHex: landHex)
            }
        }

        var completionToast = "已完成「\(task.title)」"
        if task.recur != nil, let nextISO = outcome.updatedTask.due_at, outcome.updatedTask.status == .pending {
            let nextServe = Self.formatServeMomentLabel(iso: nextISO, todayYMD: todayYMD, in: tz, prefix: "下次：")
            completionToast = "已完成「\(task.title)」· \(nextServe)"
        } else if let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz),
                  let effDays = TimeZoneHelper.daysFromYMD(effYMD),
                  let tDays = TimeZoneHelper.daysFromYMD(todayYMD),
                  (tDays - effDays) >= 1 {
            let overdueDays = tDays - effDays
            completionToast = "已完成逾期 \(overdueDays) 天的「\(task.title)」"
        } else if outcome.allSubtasksJustCleared,
                  let pid = task.parent_id,
                  let parentTask = try? repo.fetchTask(byID: pid),
                  parentTask.status == .pending {
            completionToast = "「\(parentTask.title)」子任务已全部完成"
        }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: completionToast,
            kind: .completed(taskID: task.realTaskID, prevDueAt: outcome.previousDueAt, completionRowID: outcome.completionRowID),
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
        prevID: Int?? = nil,
        priority: Int? = nil,
        planAt: String?? = nil,
        dueAt: String?? = nil,
        reminderAt: String?? = nil,
        remindOffsetMin: Int?? = nil,
        durationMin: Int?? = nil,
        bucket: TaskBucket? = nil,
        recur: RecurRule?? = nil
    ) {
        if task.isSyntheticCompletionRow { return }
        let repo = activeRepo
        let patch = LocalTaskRepository.TaskPatch(
            title: title,
            notes: notes,
            list_id: listID,
            prev_id: prevID,
            priority: priority,
            due_at: dueAt,
            plan_at: planAt,
            reminder_at: reminderAt,
            remind_offset_min: remindOffsetMin,
            duration_min: durationMin,
            bucket: bucket,
            recur: recur
        )
        guard let updated = try? repo.updateTask(id: task.realTaskID, patch: patch) else { return }

        if storageMode == .online && authSession != nil {
            // `offlineTaskPatch` 使用 `.strict()` 且不含 `notes`，因此 `notes` 走持久化待发手札字典经 `PATCH /tasks/:id` 同步
            var payload: [String: JSONValue] = [:]
            if let t = title { payload["title"] = .string(t) }
            if let lidOpt = listID {
                payload["list_id"] = lidOpt.map { .int($0) } ?? .null
            }
            if prevID != nil {
                if let pVal = updated.prev_id {
                    if pVal > 0 {
                        payload["prev_id"] = .int(pVal)
                    } else if let pTask = try? repo.fetchTask(byID: pVal), let pTemp = pTask.clientTempID {
                        payload["prev_id"] = .string(pTemp)
                    }
                } else {
                    payload["prev_id"] = .null
                }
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
            if let roOpt = remindOffsetMin {
                payload["remind_offset_min"] = roOpt.map { .int($0) } ?? .null
            }
            if let durOpt = durationMin {
                payload["duration_min"] = durOpt.map { .int($0) } ?? .null
            }
            if let b = bucket {
                payload["bucket"] = .string(b.rawValue)
            }
            if recur != nil {
                if var r = updated.recur {
                    r.anchor = nil
                    payload["recur"] = JSONValue.encodeModel(r)
                } else {
                    payload["recur"] = .null
                }
            }
            if !payload.isEmpty {
                try? repo.enqueueMutation(MutationItem(op: .taskUpdate, target_id: targetRef(for: updated), payload: payload))
            }
            if let n = notes {
                recordPendingOnlineNotesPatch(for: updated, notes: n, repo: repo)
            }
            if !payload.isEmpty || notes != nil {
                if batchReloadSuspensionDepth > 0 {
                    needsDeferredOutboxFlush = true
                } else {
                    Task { await flushOutboxAndPull() }
                }
            }
        }
        reloadAllFromActiveRepo()
    }

    // MARK: - 视觉特效触发器、钟摆拖拽排程、十二时辰轴与 3D 清酸台

    public var unlockedSealCount: Int {
        seasonalSeals.filter(\.unlocked).count
    }

    public var currentAtmosphericParticle: SeasonalSealEngine.AtmosphericParticleKind {
        if themeStyle == .festiveGilded || isSelectedDayRecipientBirthday || isTodayRecipientBirthday {
            return .birthdayGoldPetals
        }
        return SeasonalSealEngine.particleKind(forTermName: almanac?.currentTerm)
    }

    public func triggerInkBloom(normX: Double, normY: Double, colorHex: String) {
        if ambientVisualIntensity == .subtle { return }
        let burst = InkBloomBurst(normX: normX, normY: normY, colorHex: colorHex)
        inkBlooms.append(burst)
        if inkBlooms.count > 6 {
            inkBlooms.removeFirst(inkBlooms.count - 6)
        }
        let bid = burst.id
        Task {
            try? await Task.sleep(nanoseconds: 520_000_000)
            self.inkBlooms.removeAll { $0.id == bid }
        }
    }

    public func switchThemeWithCurtain(_ nextTheme: ThemeStyle, originNormX: Double = 0.86, originNormY: Double = 0.06) {
        guard nextTheme != themeStyle else { return }
        let prev = themeStyle
        let reveal = ThemeRevealTransition(
            id: UUID().uuidString,
            previousTheme: prev,
            originNormX: min(0.98, max(0.02, originNormX)),
            originNormY: min(0.98, max(0.02, originNormY)),
            startedAt: Date()
        )
        activeThemeReveal = reveal
        themeStyle = nextTheme
        let rid = reveal.id
        Task {
            try? await Task.sleep(nanoseconds: 440_000_000)
            if self.activeThemeReveal?.id == rid {
                self.activeThemeReveal = nil
            }
        }
    }

    /// 主卡片表面一键轮换「昼·宣纸 → 夜·炉火 → 窗·琉璃 → 庆·洒金」，无模态遮挡完整呈现圆形切场帷幕
    public func cycleThemeWithCurtain(originNormX: Double = 0.86, originNormY: Double = 0.52) {
        let next: ThemeStyle
        switch themeStyle {
        case .solarPaper: next = .emberNight
        case .emberNight: next = .morningGlass
        case .morningGlass: next = .bambooGrove
        case .bambooGrove: next = .festiveGilded
        case .festiveGilded: next = .indigoStarlight
        case .indigoStarlight: next = .solarPaper
        }
        switchThemeWithCurtain(next, originNormX: originNormX, originNormY: originNormY)
    }

    public func enterFocusPill() {
        if desktopStage == .compact || desktopStage == .expanded {
            stageBeforeFocusPill = desktopStage
        }
        desktopStage = .focusPill
    }

    public func exitFocusPill() {
        desktopStage = (stageBeforeFocusPill == .expanded) ? .expanded : .compact
    }

    // MARK: - 桌面可见性与窗口位置持久化

    public var isDesktopStickerHidden: Bool {
        pinMode == .menuBarOnly
    }

    public func hideDesktopSticker() {
        if pinMode != .menuBarOnly {
            lastVisiblePinMode = pinMode
            defaults.set(pinMode.rawValue, forKey: Keys.lastVisiblePinMode)
        }
        pinMode = .menuBarOnly
    }

    public func showDesktopSticker() {
        if pinMode == .menuBarOnly {
            pinMode = (lastVisiblePinMode == .menuBarOnly) ? .desktopWallpaper : lastVisiblePinMode
        }
    }

    public func toggleDesktopStickerVisibility() {
        if isDesktopStickerHidden {
            showDesktopSticker()
        } else {
            hideDesktopSticker()
        }
    }

    public var savedWindowOrigin: (x: Double, y: Double)? {
        guard defaults.object(forKey: Keys.windowOriginX) != nil,
              defaults.object(forKey: Keys.windowOriginY) != nil else { return nil }
        let x = defaults.double(forKey: Keys.windowOriginX)
        let y = defaults.double(forKey: Keys.windowOriginY)
        guard x.isFinite && y.isFinite else { return nil }
        return (x, y)
    }

    public func saveWindowOrigin(x: Double, y: Double) {
        guard x.isFinite && y.isFinite else { return }
        defaults.set(x, forKey: Keys.windowOriginX)
        defaults.set(y, forKey: Keys.windowOriginY)
    }

    public func focusAndHighlightTask(_ task: TaskItem) {
        let tz = activeTimeZone
        if let ymd = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz) {
            selectDay(ymd)
        }
        basketFilter = .all
        highlightedTaskID = task.realTaskID
        let targetID = task.realTaskID
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if self.highlightedTaskID == targetID {
                self.highlightedTaskID = nil
            }
        }
    }

    /// 当任务改期/拖拽至新时刻时，按 `remind_offset_min` 或原相对偏移量自动顺延 `reminder_at`
    private func computeShiftedReminderISO(for task: TaskItem, nextEffectiveISO: String?, in tz: TimeZone) -> String?? {
        guard task.remind_offset_min != nil || task.reminder_at != nil else { return nil }
        guard let nextISO = nextEffectiveISO,
              let nextDt = TimeZoneHelper.parseISO(nextISO, defaultTimeZone: tz) else {
            return .some(nil)
        }
        if let off = task.remind_offset_min {
            return .some(TimeZoneHelper.formatISO(nextDt.addingTimeInterval(Double(-off * 60))))
        }
        if let oldRem = task.reminder_at,
           let oldRemDt = TimeZoneHelper.parseISO(oldRem, defaultTimeZone: tz),
           let oldEff = task.effectiveISO,
           let oldEffDt = TimeZoneHelper.parseISO(oldEff, defaultTimeZone: tz) {
            let delta = nextDt.timeIntervalSince(oldEffDt)
            return .some(TimeZoneHelper.formatISO(oldRemDt.addingTimeInterval(delta)))
        }
        return nil
    }

    /// 跨区拖拽果签入指定日期格（保留原时刻，严守 `AGENTS.md`：循环任务不经拖拽挪锚点，全程可一键撤销）
    @discardableResult
    public func scheduleTaskOnDate(_ task: TaskItem, targetYMD: String) -> Bool {
        if task.isSyntheticCompletionRow || task.virtualOccurrence { return false }
        if task.recur != nil { return false }
        guard let (y, m, d) = TimeZoneHelper.parseYMD(targetYMD) else { return false }
        let tz = activeTimeZone
        var hh = 9, mm = 0
        if let curISO = task.effectiveISO, let dt = TimeZoneHelper.parseISO(curISO, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            hh = wp.hour
            mm = wp.minute
        }
        let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
        let prevPlan = task.plan_at
        let prevDue = task.due_at
        let prevRem = task.reminder_at
        let prevBucket = task.bucket
        let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)

        if task.due_at != nil {
            updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        } else {
            updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已安排到 \(targetYMD) · \(task.title)",
            kind: .rescheduled(taskID: task.realTaskID, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket),
            createdAt: Date()
        ))
        return true
    }

    /// 拖拽果签落入十二时辰刻度轴（`15m` 磁吸对齐，可一键撤销）
    @discardableResult
    public func scheduleTaskAtClock(_ task: TaskItem, dayYMD: String, hour: Int, quarterMinute: Int) -> Bool {
        if task.isSyntheticCompletionRow || task.virtualOccurrence || task.recur != nil { return false }
        guard let (y, m, d) = TimeZoneHelper.parseYMD(dayYMD) else { return false }
        let clampedHour = min(23, max(0, hour))
        let snappedQuarter = min(45, max(0, ((quarterMinute + 7) / 15) * 15))
        let tz = activeTimeZone
        let nextISO = TimeZoneHelper.formatISO(
            TimeZoneHelper.instant(year: y, month: m, day: d, hour: clampedHour, minute: snappedQuarter, in: tz)
        )
        let prevPlan = task.plan_at
        let prevDue = task.due_at
        let prevRem = task.reminder_at
        let prevBucket = task.bucket
        let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)

        if task.due_at != nil {
            updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        } else {
            updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: String(format: "已定于 %02d:%02d · %@", clampedHour, snappedQuarter, task.title),
            kind: .rescheduled(taskID: task.realTaskID, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket),
            createdAt: Date()
        ))
        return true
    }

    /// 3D「清酸台」单卡分拣动作
    public func applyTriageDecision(_ task: TaskItem, decision: TriageDecision) {
        switch decision {
        case .doToday:
            _ = scheduleTaskOnDate(task, targetYMD: todayYMD)
        case .deferTomorrow:
            let tomorrow = TimeZoneHelper.shiftYMD(todayYMD, days: 1)
            _ = scheduleTaskOnDate(task, targetYMD: tomorrow)
        case .moveToSomeday:
            if task.isSyntheticCompletionRow || task.recur != nil { return }
            let prevPlan = task.plan_at
            let prevDue = task.due_at
            let prevRem = task.reminder_at
            let prevBucket = task.bucket
            let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nil, in: tzOrDefault())
            updateTask(task, planAt: .some(nil), dueAt: .some(nil), reminderAt: shiftedRem, bucket: .someday)
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已移到「待定」· \(task.title)",
                kind: .rescheduled(taskID: task.realTaskID, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket),
                createdAt: Date()
            ))
        case .completeNow:
            toggleComplete(task)
        }
        if overdueTriageQueue.isEmpty && isOverdueTriageOpen {
            isOverdueTriageOpen = false
        }
    }

    private func tzOrDefault() -> TimeZone { activeTimeZone }

    /// 「寻签令」双栖命令与任务检索
    public func searchTasks(query: String, limit: Int = 16) -> [TaskItem] {
        (try? activeRepo.searchTasks(query: query, todayYMD: todayYMD, in: activeTimeZone, limit: limit)) ?? []
    }

    public func rescheduleTask(_ inputTask: TaskItem, dayOffsetFromToday: Int) {
        if inputTask.isSyntheticCompletionRow { return }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        if task.recur != nil { return }
        let tz = activeTimeZone
        let targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: dayOffsetFromToday)
        guard let (y, m, d) = TimeZoneHelper.parseYMD(targetYMD) else { return }
        // 保留原有墙钟时刻（全天 `00:00` 保持 `00:00`，无时刻则默认 `09:00`）
        var hh = 9, mm = 0
        if let curISO = task.effectiveISO, let dt = TimeZoneHelper.parseISO(curISO, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            hh = wp.hour
            mm = wp.minute
        }
        let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
        let prevPlan = task.plan_at
        let prevDue = task.due_at
        let prevRem = task.reminder_at
        let prevBucket = task.bucket
        let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)

        if task.due_at != nil {
            updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        } else {
            updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
        }
        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已改期至 \(targetYMD) · \(task.title)",
            kind: .rescheduled(taskID: task.realTaskID, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket),
            createdAt: Date()
        ))
    }

    /// 任务编辑弹窗全图形化保存（标题、备注、优先级、清单、自定义计划日期、可选截止日期、具体时刻、准点提醒、重复周期与 `#标签` 一站式落盘）
    public func applyDetailedTaskEdit(
        _ inputTask: TaskItem,
        title: String,
        notes: String,
        priority: Int,
        listID: Int?,
        hasDate: Bool,
        dateYMD: String,
        dueDateYMD: String? = nil,
        hasTime: Bool,
        hour: Int,
        minute: Int,
        hasReminder: Bool,
        recurChoice: String?,
        tagNames: [String]? = nil
    ) {
        if inputTask.isSyntheticCompletionRow { return }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        let tz = activeTimeZone

        var nextDue: String?? = nil
        var nextPlan: String?? = nil
        var nextRem: String?? = nil
        var nextRemOffset: Int?? = nil
        var nextBucket: TaskBucket? = nil
        var nextRecur: RecurRule?? = nil

        // 柠檬去实体清单化：禁止手动把任务写入 lemon 清单，若传入 lemon 则回落至原清单或收集箱
        var resolvedListID = listID
        if let lid = resolvedListID, lists.first(where: { $0.id == lid })?.kind == .lemon {
            resolvedListID = (task.list?.kind == .lemon) ? nil : task.list_id
        }

        if !hasDate {
            nextDue = .some(nil)
            nextPlan = .some(nil)
            nextRem = .some(nil)
            nextRemOffset = .some(nil)
            if recurChoice != nil {
                nextRecur = .some(nil)
            }
        } else if let (y, m, d) = TimeZoneHelper.parseYMD(dateYMD) {
            let hh = hasTime ? min(23, max(0, hour)) : 0
            let mm = hasTime ? min(59, max(0, minute)) : 0
            let targetISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
            nextBucket = .active

            let explicitDueISO: String? = {
                guard let dStr = dueDateYMD, !dStr.isEmpty, let (dy, dm, dd) = TimeZoneHelper.parseYMD(dStr) else { return nil }
                return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: dy, month: dm, day: dd, hour: hh, minute: mm, in: tz))
            }()

            if let choice = recurChoice {
                switch choice {
                case "none":
                    nextRecur = .some(nil)
                    if let dISO = explicitDueISO {
                        nextPlan = .some(targetISO)
                        nextDue = .some(dISO)
                    } else if task.due_at != nil && task.recur == nil && task.plan_at == nil {
                        nextDue = .some(targetISO)
                    } else {
                        nextPlan = .some(targetISO)
                        if task.recur != nil || dueDateYMD == "" { nextDue = .some(nil) }
                    }
                case "daily":
                    let r = RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: targetISO)
                    nextRecur = .some(r)
                    nextDue = .some(targetISO)
                    nextPlan = .some(targetISO)
                case "weekday":
                    let r = RecurrenceEngine.withAnchor(RecurRule(freq: .weekly, interval: 1, byWeekday: [1, 2, 3, 4, 5]), dueISO: targetISO)
                    nextRecur = .some(r)
                    nextDue = .some(targetISO)
                    nextPlan = .some(targetISO)
                case "legal_workday":
                    let r = RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday), dueISO: targetISO)
                    nextRecur = .some(r)
                    nextDue = .some(targetISO)
                    nextPlan = .some(targetISO)
                case "weekly":
                    let wd = TimeZoneHelper.daysFromYMD(dateYMD).map(TimeZoneHelper.weekday0Sun(forDays:)) ?? 1
                    let r = RecurrenceEngine.withAnchor(RecurRule(freq: .weekly, interval: 1, byWeekday: [wd]), dueISO: targetISO)
                    nextRecur = .some(r)
                    nextDue = .some(targetISO)
                    nextPlan = .some(targetISO)
                case "monthly":
                    let r = RecurrenceEngine.withAnchor(RecurRule(freq: .monthly, interval: 1, byMonthday: [d]), dueISO: targetISO)
                    nextRecur = .some(r)
                    nextDue = .some(targetISO)
                    nextPlan = .some(targetISO)
                default:
                    if let dISO = explicitDueISO {
                        nextPlan = .some(targetISO)
                        nextDue = .some(dISO)
                    } else if task.due_at != nil || task.recur != nil {
                        nextDue = .some(targetISO)
                    } else {
                        nextPlan = .some(targetISO)
                    }
                }
            } else {
                if let dISO = explicitDueISO {
                    nextPlan = .some(targetISO)
                    nextDue = .some(dISO)
                } else if task.due_at != nil || task.recur != nil {
                    nextDue = .some(targetISO)
                } else {
                    nextPlan = .some(targetISO)
                    if dueDateYMD == "" { nextDue = .some(nil) }
                }
            }

            // 正交化规则：一旦开启周期重复，若当前所属清单是单次「面包」或为空，自动归入「网球（循环习惯）」
            let willHaveRecur: Bool = {
                if let nr = nextRecur { return nr != nil }
                return task.recur != nil
            }()
            if willHaveRecur {
                let currentKind = resolvedListID.flatMap { id in lists.first(where: { $0.id == id })?.kind }
                if currentKind == nil || currentKind == .bread {
                    resolvedListID = lists.first(where: { $0.kind == .tennis })?.id ?? resolvedListID
                }
            }

            if hasReminder {
                let remH = hasTime ? hh : 9
                let remM = hasTime ? mm : 0
                let baseTarget = TimeZoneHelper.instant(year: y, month: m, day: d, hour: remH, minute: remM, in: tz)
                // 保留用户已有的提前提醒偏移量（如提前 15 分钟 `remind_offset_min = 15`），绝不粗暴归零！
                let preservedOffset = task.remind_offset_min ?? 0
                let remInstant = baseTarget.addingTimeInterval(TimeInterval(-preservedOffset * 60))
                nextRem = .some(TimeZoneHelper.formatISO(remInstant))
                nextRemOffset = .some(preservedOffset)
            } else {
                nextRem = .some(nil)
                nextRemOffset = .some(nil)
            }
        }

        // 仅在备注文本真实变更时才下发 notes，绝不在仅改标题/排期时覆盖远端结构化手札！
        let notesArg: String? = (notes != task.notes) ? notes : nil

        performBatchMutations {
            updateTask(
                task,
                title: title,
                notes: notesArg,
                listID: .some(resolvedListID),
                priority: priority,
                planAt: nextPlan,
                dueAt: nextDue,
                reminderAt: nextRem,
                remindOffsetMin: nextRemOffset,
                bucket: nextBucket,
                recur: nextRecur
            )
            if let tNames = tagNames {
                updateTaskTags(task, tagNames: tNames)
            }
        }
    }

    /// 空白图形化表单新建任务（支持计划日、截止日、时刻、准点提醒、重复规则、标签与初始子步骤一站式创建）
    @discardableResult
    public func createDetailedTask(
        title: String,
        notes: String = "",
        priority: Int = 0,
        listID: Int? = nil,
        bucket: TaskBucket = .active,
        hasDate: Bool = true,
        dateYMD: String,
        dueDateYMD: String? = nil,
        hasTime: Bool = false,
        hour: Int = 9,
        minute: Int = 0,
        hasReminder: Bool = false,
        recurChoice: String = "none",
        tagNames: [String] = [],
        subtaskTitles: [String] = []
    ) -> TaskItem? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let tz = activeTimeZone

        var resolvedListID = listID
        if let lid = resolvedListID, lists.first(where: { $0.id == lid })?.kind == .lemon {
            resolvedListID = nil
        }

        var planISO: String? = nil
        var dueISO: String? = nil
        var remISO: String? = nil
        var remOff: Int? = nil
        var rule: RecurRule? = nil

        if bucket != .someday && hasDate, let (y, m, d) = TimeZoneHelper.parseYMD(dateYMD) {
            let hh = hasTime ? min(23, max(0, hour)) : 0
            let mm = hasTime ? min(59, max(0, minute)) : 0
            let targetISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
            planISO = targetISO

            if let dStr = dueDateYMD, !dStr.isEmpty, let (dy, dm, dd) = TimeZoneHelper.parseYMD(dStr) {
                dueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: dy, month: dm, day: dd, hour: hh, minute: mm, in: tz))
            }

            switch recurChoice {
            case "daily":
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: targetISO)
            case "weekday":
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .weekly, interval: 1, byWeekday: [1, 2, 3, 4, 5]), dueISO: targetISO)
            case "legal_workday":
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1, calendarPolicy: .cn_workday), dueISO: targetISO)
            case "weekly":
                let wd = TimeZoneHelper.daysFromYMD(dateYMD).map(TimeZoneHelper.weekday0Sun(forDays:)) ?? 1
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .weekly, interval: 1, byWeekday: [wd]), dueISO: targetISO)
            case "monthly":
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .monthly, interval: 1, byMonthday: [d]), dueISO: targetISO)
            default:
                break
            }

            if rule != nil {
                dueISO = targetISO
                let currentKind = resolvedListID.flatMap { id in lists.first(where: { $0.id == id })?.kind }
                if currentKind == nil || currentKind == .bread {
                    resolvedListID = lists.first(where: { $0.kind == .tennis })?.id ?? resolvedListID
                }
            } else if resolvedListID != nil && lists.first(where: { $0.id == resolvedListID })?.kind == .tennis {
                // 在「网球（循环习惯）」清单新建任务默认自动赋予「每天」循环，杜绝无循环网球卡顿心智
                rule = RecurrenceEngine.withAnchor(RecurRule(freq: .daily, interval: 1), dueISO: targetISO)
                dueISO = targetISO
            }

            if hasReminder {
                let remH = hasTime ? hh : 9
                let remM = hasTime ? mm : 0
                remISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: remH, minute: remM, in: tz))
                remOff = 0
            }
        }

        return performBatchMutations {
            let draft = TaskDraft(
                title: clean,
                notes: notes.isEmpty ? nil : notes,
                list_id: resolvedListID,
                due_at: dueISO,
                plan_at: planISO,
                reminder_at: remISO,
                remind_offset_min: remOff,
                priority: priority,
                bucket: bucket,
                recur: rule,
                tag_names: tagNames.isEmpty ? nil : tagNames
            )
            guard let created = createTask(draft: draft) else { return nil }
            for sub in subtaskTitles {
                let st = sub.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !st.isEmpty else { continue }
                _ = createTask(draft: TaskDraft(
                    title: st,
                    list_id: resolvedListID,
                    parent_id: created.realTaskID
                ))
            }
            return (try? activeRepo.fetchTask(byID: created.realTaskID)) ?? created
        }
    }

    public func updateTaskTags(_ inputTask: TaskItem, tagNames: [String]) {
        guard !inputTask.isSyntheticCompletionRow else { return }
        guard let updated = try? activeRepo.setTaskTags(taskID: inputTask.realTaskID, tagNames: tagNames) else { return }
        if storageMode == .online && authSession != nil {
            let names = updated.tags.map { JSONValue.string($0.name) }
            try? activeRepo.enqueueMutation(MutationItem(
                op: .taskUpdate,
                target_id: targetRef(for: updated),
                payload: ["tag_names": .array(names)]
            ))
            if batchReloadSuspensionDepth > 0 {
                needsDeferredOutboxFlush = true
            } else {
                Task { await flushOutboxAndPull() }
            }
        }
        reloadAllFromActiveRepo()
    }

    // MARK: - 自建清单管理、暂缓阁（Someday）与回收站操作

    @discardableResult
    public func createUserCustomList(name: String, color: String = "#C8362B") -> TaskList? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let created = try? activeRepo.createCustomList(name: trimmed, color: color) else { return nil }
        if storageMode == .online, let session = authSession {
            let client = apiClient
            Task {
                _ = try? await client.createList(session: session, name: trimmed, color: color)
                await triggerSyncNow()
            }
        }
        reloadAllFromActiveRepo()
        return created
    }

    public func updateUserCustomList(id: Int, name: String, color: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard (try? activeRepo.updateCustomList(id: id, name: trimmed, color: color)) != nil else { return }
        if storageMode == .online, let session = authSession, id > 0 {
            let client = apiClient
            Task {
                _ = try? await client.updateList(session: session, listID: id, name: trimmed, color: color)
                await triggerSyncNow()
            }
        }
        reloadAllFromActiveRepo()
    }

    public func deleteUserCustomList(id: Int) {
        if basketFilter == .customList(id) {
            basketFilter = .all
        }
        try? activeRepo.deleteCustomList(id: id)
        if storageMode == .online, let session = authSession, id > 0 {
            let client = apiClient
            Task {
                try? await client.deleteList(session: session, listID: id)
                await triggerSyncNow()
            }
        }
        reloadAllFromActiveRepo()
    }

    public func reorderUserCustomLists(orderedIDs: [Int]) {
        try? activeRepo.reorderCustomLists(orderedIDs: orderedIDs)
        reloadAllFromActiveRepo()
    }

    /// 多选整理条批量操作（1:1 严守 `AGENTS.md`：
    /// - 移清单：移到原清单是空操作、不断延续链，移到别的清单才断；
    /// - 改期：支持今天 / 明天 / 下周一，只换日期、时刻不变，循环任务不动并计入 `skippedRecurring`；
    /// - 删除：统一软删时间戳 + 单张原子撤销凭条）
    @discardableResult
    public func performUserBatchAction(
        taskIDs: Set<Int>,
        action: BatchTaskAction
    ) -> (affected: Int, skippedRecurring: Int) {
        guard !taskIDs.isEmpty else { return (0, 0) }
        let repo = activeRepo
        let tz = activeTimeZone
        let resolvedTasks: [TaskItem] = taskIDs.sorted().compactMap { rawID in
            guard rawID != 0 else { return nil }
            return try? repo.fetchTask(byID: rawID)
        }
        guard !resolvedTasks.isEmpty else { return (0, 0) }

        switch action {
        case .complete:
            var completedCount = 0
            performBatchMutations {
                for task in resolvedTasks where task.status == .pending && !task.virtualOccurrence {
                    if let outcome = try? repo.completeTask(id: task.realTaskID, in: tz) {
                        completedCount += 1
                        if storageMode == .online && authSession != nil {
                            let ref = targetRef(for: task)
                            var payload: [String: JSONValue] = [:]
                            if task.recur != nil, let occ = outcome.previousDueAt {
                                payload["occurrence"] = .string(occ)
                            }
                            try? repo.enqueueMutation(MutationItem(op: .taskComplete, target_id: ref, payload: payload))
                            needsDeferredOutboxFlush = true
                        }
                    }
                }
            }
            if completedCount > 0 {
                triggerInkBloom(normX: 0.5, normY: 0.45, colorHex: FruitKind.tanghulu.defaultColorHex)
                let remainingPending = todayTasks.filter { $0.status == .pending }.count
                if remainingPending == 0 && !todayTasks.isEmpty {
                    celebrationSealVisible = true
                    Task {
                        try? await Task.sleep(nanoseconds: 2_400_000_000)
                        self.celebrationSealVisible = false
                    }
                }
            }
            return (completedCount, 0)

        case .moveList(let rawTargetListID):
            let targetListID: Int? = {
                guard let lid = rawTargetListID else { return nil }
                return lists.first(where: { $0.id == lid })?.kind == .lemon ? nil : lid
            }()
            var snapshots: [TaskMutationSnapshot] = []
            performBatchMutations {
                for task in resolvedTasks {
                    // 严守 `AGENTS.md`：「移到原清单」是空操作、不断延续链！
                    guard task.list_id != targetListID else { continue }
                    snapshots.append(contentsOf: makeMutationSnapshotsForListChange(task, nextListID: targetListID))
                    updateTask(task, listID: .some(targetListID))
                }
            }
            if !snapshots.isEmpty {
                let targetName = targetListID.flatMap { id in lists.first(where: { $0.id == id })?.shortName } ?? "收集箱"
                pushUndoTicket(UndoTicket(
                    id: UUID().uuidString,
                    message: "已移入「\(targetName)」（\(snapshots.count) 项）",
                    kind: .batchMutated(snapshots: snapshots),
                    createdAt: Date()
                ))
            }
            return (snapshots.count, 0)

        case .reschedule(let targetYMD, let label):
            guard let (y, m, d) = TimeZoneHelper.parseYMD(targetYMD) else { return (0, 0) }
            var snapshots: [TaskMutationSnapshot] = []
            var skippedRecurring = 0
            performBatchMutations {
                for task in resolvedTasks {
                    if task.recur != nil {
                        skippedRecurring += 1
                        continue
                    }
                    var hh = 0
                    var mm = 0
                    if let curISO = task.effectiveISO,
                       let dt = TimeZoneHelper.parseISO(curISO, defaultTimeZone: tz) {
                        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
                        hh = wp.hour
                        mm = wp.minute
                    }
                    let nextISO = TimeZoneHelper.formatISO(
                        TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz)
                    )
                    snapshots.append(makeMutationSnapshot(for: task))
                    let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)
                    if task.due_at != nil && task.plan_at == nil {
                        updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
                    } else if let curPlan = task.plan_at,
                              let curDue = task.due_at,
                              let pYMD = TimeZoneHelper.ymd(of: curPlan, in: tz),
                              let dYMD = TimeZoneHelper.ymd(of: curDue, in: tz),
                              dYMD < targetYMD || pYMD == dYMD {
                        updateTask(task, planAt: .some(nextISO), dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
                    } else {
                        updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
                    }
                }
            }
            if !snapshots.isEmpty || skippedRecurring > 0 {
                let skipSuffix = skippedRecurring > 0 ? "（跳过 \(skippedRecurring) 项循环）" : ""
                pushUndoTicket(UndoTicket(
                    id: UUID().uuidString,
                    message: snapshots.isEmpty
                        ? "未改期\(skipSuffix)"
                        : "已改期至\(label)（\(snapshots.count) 项）\(skipSuffix)",
                    kind: .batchMutated(snapshots: snapshots),
                    createdAt: Date()
                ))
            }
            return (snapshots.count, skippedRecurring)

        case .delete:
            let sharedStamp = TimeZoneHelper.formatISO(Date())
            var deletedIDs: [Int] = []
            var onlineRefs: [TargetRef] = []
            for task in resolvedTasks {
                if (try? repo.softDeleteTask(id: task.realTaskID, sharedStamp: sharedStamp)) != nil {
                    deletedIDs.append(task.realTaskID)
                    if storageMode == .online && authSession != nil {
                        let ref = targetRef(for: task)
                        onlineRefs.append(ref)
                        try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: ref))
                    }
                }
            }
            if !deletedIDs.isEmpty {
                pushUndoTicket(UndoTicket(
                    id: UUID().uuidString,
                    message: "已删除 \(deletedIDs.count) 项任务",
                    kind: .softDeleted(taskIDs: deletedIDs, deletedStamp: sharedStamp, onlineTargets: onlineRefs),
                    createdAt: Date()
                ))
                if !onlineRefs.isEmpty {
                    Task { await flushOutboxAndPull() }
                }
                reloadAllFromActiveRepo()
            }
            return (deletedIDs.count, 0)
        }
    }

    public func moveTaskToSomeday(_ task: TaskItem) {
        guard !task.isSyntheticCompletionRow, task.recur == nil else { return }
        let prevPlan = task.plan_at
        let prevDue = task.due_at
        let prevRem = task.reminder_at
        let prevBucket = task.bucket
        updateTask(task, planAt: .some(nil), dueAt: .some(nil), reminderAt: .some(nil), bucket: .someday)
        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已移到「待定」· \(task.title)",
            kind: .rescheduled(taskID: task.realTaskID, prevPlanAt: prevPlan, prevDueAt: prevDue, prevReminderAt: prevRem, prevBucket: prevBucket),
            createdAt: Date()
        ))
    }

    public func scheduleSomedayTaskToToday(_ task: TaskItem) {
        rescheduleTask(task, dayOffsetFromToday: 0)
    }

    public func restoreTrashItem(_ item: LocalTaskRepository.DeletedTrashItem) {
        try? activeRepo.restoreSoftDeletedTask(id: item.id, deletedStamp: item.deletedAt)
        if storageMode == .online, let session = authSession, item.id > 0 {
            let client = apiClient
            Task {
                _ = try? await client.restoreTask(session: session, taskID: item.id)
                await triggerSyncNow()
            }
        }
        reloadAllFromActiveRepo()
    }

    public func permanentlyDeleteTrashItem(_ item: LocalTaskRepository.DeletedTrashItem) {
        try? activeRepo.permanentlyDeleteTrashTask(id: item.id)
        reloadAllFromActiveRepo()
    }

    public func emptyAllTrash() {
        try? activeRepo.emptyTrash()
        reloadAllFromActiveRepo()
    }

    public func deleteTaskWithEraser(_ task: TaskItem) {
        // 合成循环打卡日志行不对应独立服务端任务，点擦除等价于撤销该次打卡，绝不将合成负数 ID 发往服务端 `task.delete`
        if task.isSyntheticCompletionRow {
            undoComplete(taskID: task.realTaskID, restoreDueAt: task.due_at, completionRowID: task.completionLogID)
            return
        }

        let repo = activeRepo
        let target = targetRef(for: task)
        let detachedSuccID = (try? repo.fetchDirectActiveSuccessor(of: task.realTaskID))?.realTaskID
        guard let stamp = try? repo.softDeleteTask(id: task.realTaskID) else { return }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已删除「\(task.title)」",
            kind: .softDeleted(taskIDs: [task.realTaskID], deletedStamp: stamp, onlineTargets: [target], detachedSuccessorID: detachedSuccID),
            createdAt: Date()
        ))

        if storageMode == .online && authSession != nil {
            try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: target))
            Task { await flushOutboxAndPull() }
        }
        reloadAllFromActiveRepo()
    }

    /// 展卷态底部汇总橡皮擦：「收纳折叠选中日已完成列表」（不删库、不发 `task.delete`、完整保留竹签与月历 `✓N` 统计）
    public func sweepCompletedTodayWithEraser() {
        let repo = activeRepo
        let prevKeys = loadFoldedDoneKeys(for: selectedDayYMD, repo: repo)
        let visibleDone = selectedDayTasks.filter {
            $0.status == .done && !prevKeys.contains(Self.completedRowHideKey(for: $0))
        }
        guard !visibleDone.isEmpty else { return }

        var updatedKeys = prevKeys
        for item in visibleDone {
            updatedKeys.insert(Self.completedRowHideKey(for: item))
        }
        saveFoldedDoneKeys(updatedKeys, for: selectedDayYMD, repo: repo)
        isShowingFoldedCompleted = false

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已收起 \(visibleDone.count) 项已完成任务",
            kind: .foldedCompleted(dayYMD: selectedDayYMD, previousKeys: prevKeys),
            createdAt: Date()
        ))

        reloadAllFromActiveRepo()
    }

    public func toggleShowFoldedCompleted() {
        isShowingFoldedCompleted.toggle()
    }

    public func restoreFoldedCompletedForSelectedDay() {
        let repo = activeRepo
        saveFoldedDoneKeys([], for: selectedDayYMD, repo: repo)
        isShowingFoldedCompleted = false
        reloadAllFromActiveRepo()
    }

    public func performUndo(_ ticket: UndoTicket) {
        undoStack.removeAll { $0.id == ticket.id }
        let repo = activeRepo
        switch ticket.kind {
        case .completed(let taskID, let prevDueAt, let completionRowID):
            undoComplete(taskID: taskID, restoreDueAt: prevDueAt, completionRowID: completionRowID)

        case .softDeleted(let taskIDs, let stamp, let onlineTargets, let detachedSuccessorID):
            for tid in taskIDs {
                try? repo.restoreSoftDeletedTask(id: tid, deletedStamp: stamp)
            }
            var canReattachSuccessorLocally = (storageMode == .standalone)

            if storageMode == .online, let session = authSession {
                var serverIDsToRestore: [Int] = []
                for (idx, tid) in taskIDs.enumerated() {
                    let target: TargetRef = idx < onlineTargets.count ? onlineTargets[idx] : .id(tid)
                    let cancelledLocal = (try? repo.cancelQueuedDeleteIfPresent(for: target)) ?? false
                    if cancelledLocal {
                        canReattachSuccessorLocally = true
                    } else if tid > 0 {
                        serverIDsToRestore.append(tid)
                    }
                }
                if !serverIDsToRestore.isEmpty {
                    Task {
                        for sid in serverIDsToRestore {
                            _ = try? await self.apiClient.restoreTask(session: session, taskID: sid)
                        }
                        await self.triggerSyncNow()
                    }
                }
            }

            if canReattachSuccessorLocally,
               let succID = detachedSuccessorID,
               let restoredID = taskIDs.first,
               let succTask = try? repo.fetchTask(byID: succID),
               succTask.prev_id == nil,
               (try? repo.fetchDirectActiveSuccessor(of: restoredID)) == nil {
                _ = try? repo.updateTask(id: succID, patch: .init(prev_id: .some(restoredID)))
            }
            reloadAllFromActiveRepo()

        case .foldedCompleted(let dayYMD, let previousKeys):
            saveFoldedDoneKeys(previousKeys, for: dayYMD, repo: repo)
            isShowingFoldedCompleted = false
            reloadAllFromActiveRepo()

        case .rescheduled(let taskID, let prevPlanAt, let prevDueAt, let prevReminderAt, let prevBucket):
            if let existing = try? repo.fetchTask(byID: taskID) {
                updateTask(
                    existing,
                    planAt: .some(prevPlanAt),
                    dueAt: .some(prevDueAt),
                    reminderAt: .some(prevReminderAt),
                    bucket: prevBucket
                )
            }

        case .batchCreated(let taskIDs):
            for tid in taskIDs {
                if let existing = try? repo.fetchTask(byID: tid) {
                    let target = targetRef(for: existing)
                    _ = try? repo.softDeleteTask(id: tid)
                    if storageMode == .online && authSession != nil {
                        try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: target))
                    }
                }
            }
            if storageMode == .online && authSession != nil {
                Task { await flushOutboxAndPull() }
            }
            reloadAllFromActiveRepo()

        case .batchMutated(let snapshots, let createdTaskIDs):
            for cid in createdTaskIDs {
                if let createdItem = try? repo.fetchTask(byID: cid) {
                    let target = targetRef(for: createdItem)
                    _ = try? repo.softDeleteTask(id: cid)
                    if storageMode == .online && authSession != nil {
                        try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: target))
                    }
                }
            }
            for snap in snapshots {
                if let existing = try? repo.fetchTask(byID: snap.taskID) {
                    updateTask(
                        existing,
                        listID: .some(snap.prevListID),
                        prevID: .some(snap.prevPrevID),
                        priority: snap.prevPriority,
                        planAt: .some(snap.prevPlanAt),
                        dueAt: .some(snap.prevDueAt),
                        reminderAt: .some(snap.prevReminderAt),
                        durationMin: .some(snap.prevDurationMin),
                        bucket: snap.prevBucket,
                        recur: .some(snap.prevRecur)
                    )
                }
            }
            if !createdTaskIDs.isEmpty {
                if storageMode == .online && authSession != nil {
                    Task { await flushOutboxAndPull() }
                }
                reloadAllFromActiveRepo()
            }
        }
    }

    public func dismissUndo(_ ticketID: String) {
        undoStack.removeAll { $0.id == ticketID }
    }

    private func undoComplete(taskID: Int, restoreDueAt: String?, completionRowID: Int?) {
        let repo = activeRepo
        let existing = try? repo.fetchTask(byID: taskID)
        _ = try? repo.uncompleteTask(id: taskID, restoreDueAt: restoreDueAt, completionRowID: completionRowID, in: activeTimeZone)

        if storageMode == .online && authSession != nil {
            let ref: TargetRef
            var payload: [String: JSONValue] = [:]
            if let item = existing {
                ref = targetRef(for: item)
                if item.recur == nil, let cAt = item.completed_at {
                    payload["completed_at"] = .string(cAt)
                }
            } else {
                ref = .id(taskID)
            }
            try? repo.enqueueMutation(MutationItem(op: .taskUncomplete, target_id: ref, payload: payload))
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
        let rid = task.realTaskID
        if rid > 0 {
            return .id(rid)
        }
        return .temp(task.clientTempID ?? "tmp_\(abs(rid))")
    }

    private func remapPromotedTaskIDs(_ negToServer: [Int: Int]) {
        guard !negToServer.isEmpty else { return }
        undoStack = undoStack.map { ticket in
            var copy = ticket
            copy.kind = ticket.kind.remapped(with: negToServer)
            return copy
        }
        var nextExpanded = Set<Int>()
        for pid in expandedSubtaskParentIDs {
            nextExpanded.insert(negToServer[pid] ?? pid)
        }
        expandedSubtaskParentIDs = nextExpanded

        var nextArriving = Set<String>()
        for key in arrivingKeys {
            if key.hasPrefix("t-"), let oldID = Int(key.dropFirst(2)), let mapped = negToServer[oldID] {
                nextArriving.insert("t-\(mapped)")
            } else {
                nextArriving.insert(key)
            }
        }
        arrivingKeys = nextArriving

        if let fID = focusBoundTaskID, let mapped = negToServer[fID] {
            focusBoundTaskID = mapped
        }
        if let sealID = pendingSealPromptTaskID, let mapped = negToServer[sealID] {
            pendingSealPromptTaskID = mapped
        }
        if let serveID = pendingServeRuleTaskID, let mapped = negToServer[serveID] {
            pendingServeRuleTaskID = mapped
        }
    }

    // MARK: - 联机待发手札备注缓冲（兼容离线编辑备注、重连后自动 PATCH）

    private func loadPendingOnlineNotesPatches(repo: LocalTaskRepository) -> [String: String] {
        guard let raw = repo.getMeta("pending_notes_patches"),
              let data = raw.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }

    private func savePendingOnlineNotesPatches(_ dict: [String: String], repo: LocalTaskRepository) {
        if dict.isEmpty {
            try? repo.setMeta("pending_notes_patches", value: nil)
        } else if let data = try? JSONEncoder().encode(dict),
                  let json = String(data: data, encoding: .utf8) {
            try? repo.setMeta("pending_notes_patches", value: json)
        }
    }

    private func recordPendingOnlineNotesPatch(for task: TaskItem, notes: String, repo: LocalTaskRepository) {
        var dict = loadPendingOnlineNotesPatches(repo: repo)
        let key: String
        if task.realTaskID > 0 {
            key = "id:\(task.realTaskID)"
        } else if let t = task.clientTempID {
            key = "temp:\(t)"
        } else {
            key = "id:\(task.realTaskID)"
        }
        dict[key] = notes
        savePendingOnlineNotesPatches(dict, repo: repo)
    }

    private func flushPendingOnlineNotesPatches(
        session: AuthSession,
        repo: LocalTaskRepository,
        idMap: [String: Int]
    ) async throws {
        let dict = loadPendingOnlineNotesPatches(repo: repo)
        guard !dict.isEmpty else { return }

        // 先复制完整待发字典，仅在每条请求真实返回成功后才从 remaining 移除，绝不在单条断网 catch 分支抹杀尚未遍历的其他离线备注！
        var remaining = dict
        for (key, notesText) in dict {
            var resolvedServerID: Int?
            if key.hasPrefix("id:"), let idVal = Int(key.dropFirst(3)), idVal > 0 {
                resolvedServerID = idVal
            } else if key.hasPrefix("temp:") {
                let tempKey = String(key.dropFirst(5))
                if let mapped = idMap[tempKey] {
                    resolvedServerID = mapped
                }
            }

            if let sid = resolvedServerID {
                do {
                    _ = try await apiClient.patchTaskNotes(session: session, taskID: sid, notes: notesText)
                    remaining.removeValue(forKey: key)
                    remaining.removeValue(forKey: "id:\(sid)")
                } catch let apiErr as GuoQianAPIClient.APIError where apiErr.status == 404 {
                    // 远端任务已被删除，丢弃过期备注补丁
                    remaining.removeValue(forKey: key)
                } catch {
                    remaining.removeValue(forKey: key)
                    remaining["id:\(sid)"] = notesText
                    savePendingOnlineNotesPatches(remaining, repo: repo)
                    throw error
                }
            }
        }
        savePendingOnlineNotesPatches(remaining, repo: repo)
    }

    private func reapplyUnsentNotesPatchesLocally(repo: LocalTaskRepository) {
        let dict = loadPendingOnlineNotesPatches(repo: repo)
        for (key, notesText) in dict {
            if key.hasPrefix("id:"), let idVal = Int(key.dropFirst(3)) {
                _ = try? repo.updateTask(id: idVal, patch: .init(notes: notesText))
            }
        }
    }

    // MARK: - 拉链番茄专注封签舱（自然结束时自动同步 `focus.create`）

    public func toggleFocusZipper(
        locked: Bool,
        taskTitle: String? = nil,
        taskID: Int? = nil,
        overrideDurationMinutes: Int? = nil
    ) {
        isFocusLocked = locked
        focusTimer?.invalidate()
        focusTimer = nil

        if locked {
            if let title = taskTitle {
                focusBoundTaskTitle = title
            }
            if let tid = taskID {
                focusBoundTaskID = tid
            }
            let sessionMins = max(1, min(240, overrideDurationMinutes ?? focusDurationMinutes))
            activeFocusSessionMinutes = sessionMins
            focusRemainingSeconds = max(60, sessionMins * 60)
            focusTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.stepFocusSecond()
                }
            }
        } else {
            activeFocusSessionMinutes = focusDurationMinutes
            focusRemainingSeconds = max(60, focusDurationMinutes * 60)
            isFocusZipperExpanded = false
            isIncenseCurtainOpen = false
            if desktopStage == .focusPill {
                exitFocusPill()
            }
        }
    }

    public func stepFocusSecond() {
        guard isFocusLocked else { return }
        if focusRemainingSeconds > 1 {
            focusRemainingSeconds -= 1
        } else {
            completeFocusSessionNaturally()
        }
    }

    private func completeFocusSessionNaturally() {
        focusRemainingSeconds = 0
        isFocusLocked = false
        isFocusZipperExpanded = false
        isIncenseCurtainOpen = false
        if desktopStage == .focusPill {
            exitFocusPill()
        }
        focusTimer?.invalidate()
        focusTimer = nil

        let completedDay = TimeZoneHelper.todayKey(in: activeTimeZone)
        let durMin = max(1, min(240, activeFocusSessionMinutes))
        activeFocusSessionMinutes = focusDurationMinutes
        focusRemainingSeconds = max(60, focusDurationMinutes * 60)
        try? activeRepo.addFocusMinutes(dayYMD: completedDay, minutes: durMin)
        if storageMode == .online && authSession != nil {
            var payload: [String: JSONValue] = [
                "duration_min": .int(durMin),
                "completed_on": .string(completedDay)
            ]
            if let title = focusBoundTaskTitle, !title.isEmpty {
                payload["task_title"] = .string(title)
            }
            if let tid = focusBoundTaskID, tid > 0 {
                payload["task_id"] = .int(tid)
            }
            try? activeRepo.enqueueMutation(MutationItem(op: .focusCreate, payload: payload))
            Task { await flushOutboxAndPull() }
        }
        reloadAllFromActiveRepo()

        celebrationSealVisible = true
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            self.celebrationSealVisible = false
        }
    }

    // MARK: - 单机自定义存储路径与双向兼容 JSON 备份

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

    /// 检查目标文件夹下是否已存在非空的 `guoqian_local.sqlite`（且与当前路径不同），供 UI 弹窗询问「加载现有库 / 备份后覆盖」
    public func standaloneDatabaseExists(in folderURL: URL) -> Bool {
        let targetDBFile = folderURL.appendingPathComponent("guoqian_local.sqlite")
        guard targetDBFile.path != standaloneDBPath else { return false }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: targetDBFile.path),
              let size = attrs[.size] as? UInt64,
              size > 0 else {
            return false
        }
        return true
    }

    public func changeStandaloneDirectory(
        to newFolderURL: URL,
        copyCurrentData: Bool,
        backupExistingFirst: Bool = true
    ) throws {
        try FileManager.default.createDirectory(at: newFolderURL, withIntermediateDirectories: true)
        let targetDBFile = newFolderURL.appendingPathComponent("guoqian_local.sqlite")

        if targetDBFile.path != standaloneDBPath {
            if copyCurrentData {
                if backupExistingFirst && FileManager.default.fileExists(atPath: targetDBFile.path) {
                    let fmt = DateFormatter()
                    fmt.dateFormat = "yyyyMMdd-HHmmss"
                    let backupURL = newFolderURL.appendingPathComponent("guoqian_local.bak-\(fmt.string(from: Date())).sqlite")
                    if let oldDB = try? SQLiteDatabase(path: targetDBFile.path) {
                        try? oldDB.atomicCopyDatabase(to: backupURL.path)
                        oldDB.close()
                    } else {
                        try? FileManager.default.copyItem(at: targetDBFile, to: backupURL)
                    }
                }
                // 使用 `VACUUM INTO` 原子级完整复制全表（含 `completions`、`merged_fingerprints`、`kv_meta`）
                try standaloneRepo.db.atomicCopyDatabase(to: targetDBFile.path)
                let newDB = try SQLiteDatabase(path: targetDBFile.path)
                let newRepo = try LocalTaskRepository(db: newDB, seedStarterDataIfEmpty: false)
                standaloneRepo.db.close()
                standaloneRepo = newRepo
            } else {
                let newDB = try SQLiteDatabase(path: targetDBFile.path)
                let newRepo = try LocalTaskRepository(db: newDB, seedStarterDataIfEmpty: true)
                standaloneRepo.db.close()
                standaloneRepo = newRepo
            }
        }

        standaloneDBPath = targetDBFile.path
        defaults.set(newFolderURL.path, forKey: Keys.customStandaloneDir)
        if syncErrorBanner?.contains("自定义文件夹") == true {
            syncErrorBanner = nil
        }
        reloadAllFromActiveRepo()
    }

    public func exportStandaloneJSON(to fileURL: URL) throws {
        let snap = try activeRepo.exportSnapshot(timezone: activeTimeZone.identifier)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(snap)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func importStandaloneJSON(from fileURL: URL) throws -> (taskCount: Int, completionCount: Int) {
        let data = try Data(contentsOf: fileURL)
        let result = try standaloneRepo.importFlexibleJSONData(data)
        reloadAllFromActiveRepo()
        return result
    }

    // MARK: - Outbox 永久错误恢复动作

    public func retryFailedOutboxInInbox() async {
        guard let repo = onlineRepo else { return }
        try? repo.retryPermanentErrorsInInbox()
        syncErrorBanner = nil
        reloadAllFromActiveRepo()
        await triggerSyncNow()
    }

    public func discardFailedOutbox() {
        guard let repo = onlineRepo else { return }
        try? repo.discardPermanentErrorOutbox()
        syncErrorBanner = nil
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
        inkBlooms.removeAll()
        activeThemeReveal = nil
        recentlyClearedSubtaskParentID = nil
        isOverdueTriageOpen = false
        isCommandPaletteOpen = false
        isIncenseCurtainOpen = false
        isAiComposerOpen = false
        isDailyPlanSheetOpen = false
        isDailyReviewSheetOpen = false
        isCountdownCabinetOpen = false
        activeReminderAlerts.removeAll()
        pendingSealPromptTaskID = nil
        activeSealCeremonyTitle = nil
        pendingServeRuleTaskID = nil
        isFruitAtelierActive = true
        lastIcsCacheKey = nil
        expandedSubtaskParentIDs.removeAll()
        isShowingFoldedCompleted = false
        basketFilter = .all
        if isFocusLocked {
            toggleFocusZipper(locked: false)
        }
        if desktopStage == .focusPill {
            exitFocusPill()
        }
        focusBoundTaskTitle = nil
        focusBoundTaskID = nil
    }

    public func mergeLocalDataToCloud() async throws -> CloudMergeService.MergeReport {
        guard let session = authSession else {
            throw GuoQianAPIClient.APIError(message: "请先登录云同步账号", status: 401)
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
            // 1. 先冲刷本地 Outbox 离线变更队列与待发手札备注补丁
            try await drainOutbox(session: session, repo: repo)

            // 2. 读取 workspace/state 校验用户时区与业务版本
            let state = try await apiClient.fetchWorkspaceState(session: session)
            if state.user.timezone != authSession?.user.timezone {
                var updatedSession = session
                updatedSession.user = state.user
                authSession = updatedSession
                try? KeychainStore.saveSession(updatedSession)
            }

            // 3. 增量拉取 /sync/pull（首次或 full_reset 时拉取完整基线，绝不让循环打卡覆盖 pending 母任务）
            let savedEpoch = repo.getMeta("sync_epoch").flatMap(Int.init)
            let savedSeq = repo.getMeta("sync_seq").flatMap(Int.init)

            var curEpoch = savedEpoch
            var curSeq = savedSeq
            var page = 0
            var baselineTruncated = false
            var hasMoreRemaining = false
            while page < 100 {
                page += 1
                let pull = try await apiClient.syncPull(session: session, epoch: curEpoch, sinceSeq: curSeq)

                if pull.full_reset || (forceBaselineIfEmpty && savedSeq == nil) {
                    // 严守事务原子性：必须在 fetchBaseline 完整拉取成功后，与基线数据在同一个 SQLite 事务内原子写入 sync_epoch / sync_seq！
                    let baseline = try await apiClient.fetchBaseline(session: session)
                    baselineTruncated = baseline.truncated
                    try repo.replaceRemoteBaseline(
                        lists: baseline.lists,
                        tags: baseline.tags,
                        tasks: baseline.tasks,
                        todayRecurringCompletions: baseline.todayRecurringCompletions,
                        remoteCalendarSubscriptions: baseline.calendarSubscriptions,
                        syncEpoch: pull.epoch,
                        syncSeq: pull.next_seq
                    )
                    curEpoch = pull.epoch
                    curSeq = pull.next_seq
                    reapplyUnsentNotesPatchesLocally(repo: repo)
                    hasMoreRemaining = false
                    break
                } else {
                    try repo.applyIncrementalDelta(pull, syncEpoch: pull.epoch, syncSeq: pull.next_seq)
                    curEpoch = pull.epoch
                    curSeq = pull.next_seq
                    reapplyUnsentNotesPatchesLocally(repo: repo)
                    hasMoreRemaining = pull.has_more
                    if !pull.has_more { break }
                }
            }

            // 对尚未缓存 `.ics` 正文的远端订阅自动拉取日程内容
            let subsNeedingFetch = ((try? repo.fetchCalendarSubscriptions()) ?? []).filter {
                !$0.url.hasPrefix("local://") && ($0.raw_ics_cache ?? "").isEmpty
            }
            for sub in subsNeedingFetch {
                _ = await fetchSingleSubscriptionIcs(sub, targetRepo: repo)
            }

            if !hasMoreRemaining {
                lastKnownRemoteTaskRev = state.revisions["tasks"]
            }
            lastKnownRemoteCalendarRev = state.revisions["calendar"]
            let syncWP = TimeZoneHelper.wallParts(of: Date(), in: activeTimeZone)
            let timeStamp = String(format: "%02d:%02d:%02d", syncWP.hour, syncWP.minute, syncWP.second)
            lastSyncText = baselineTruncated
                ? "已同步 \(timeStamp)（未完成超 500 条，仅显示前 500 条）"
                : "已同步 \(timeStamp)"

            let permErrors = (try? repo.loadPermanentErrorOutbox()) ?? []
            if let firstPerm = permErrors.first {
                syncErrorBanner = "有 \(permErrors.count) 项修改未能同步：\(firstPerm.lastError ?? "格式不符")（可在设置中处理）"
            } else {
                syncErrorBanner = nil
            }
        } catch let apiErr as GuoQianAPIClient.APIError {
            // 仅当发起请求时的令牌仍是当前活跃令牌时，才将 401 session_expired 当作会话失效（遵守 `AGENTS.md`）
            if apiErr.isSessionExpired && authSession?.token == usedToken {
                logoutOnlineAccount()
                syncErrorBanner = "登录已过期，请重新登录"
            } else {
                syncErrorBanner = apiErr.message
                let pending = (try? repo.loadOutbox(includePermanentErrors: false).count) ?? 0
                lastSyncText = "离线使用中（有 \(pending) 项待同步）"
            }
        } catch {
            syncErrorBanner = error.localizedDescription
            lastSyncText = "离线使用中"
        }
    }

    private func flushOutboxAndPull() async {
        await triggerSyncNow()
    }

    private func drainOutbox(session: AuthSession, repo: LocalTaskRepository) async throws {
        let rows = try repo.loadOutbox(includePermanentErrors: false)
        var crossIDMap: [String: Int] = [:]

        if !rows.isEmpty {
            let batchSize = 50
            var idx = 0
            while idx < rows.count {
                let end = min(rows.count, idx + batchSize)
                let batchItems = rows[idx..<end].map { $0.item.rewritten(with: crossIDMap) }
                let itemByMutID = Dictionary(uniqueKeysWithValues: batchItems.map { ($0.mutation_id, $0) })
                let resp = try await apiClient.syncPush(session: session, mutations: batchItems)
                for (k, v) in resp.id_map {
                    crossIDMap[k] = v
                }

                var succeeded = Set<String>()
                var failures: [String: (status: Int, message: String)] = [:]
                for res in resp.results {
                    let origItem = itemByMutID[res.mutation_id]
                    // 仅 `res.ok == true` 或幂等删除遇到远端已不存在（`task.delete` + `404`）可出队；
                    // `task.create` 等遇到 404/400/409/424 绝不误删，转入永久错误隔离池供用户救回！
                    if res.ok || (origItem?.op == .taskDelete && res.status == 404) {
                        succeeded.insert(res.mutation_id)
                    } else {
                        failures[res.mutation_id] = (
                            status: res.status,
                            message: res.error ?? "同步失败（HTTP \(res.status)）"
                        )
                    }
                }

                let negToServer = try repo.completeOutboxPush(
                    succeededMutationIDs: succeeded,
                    idMap: resp.id_map,
                    failuresByMutationID: failures
                )
                remapPromotedTaskIDs(negToServer)
                idx = end
            }
        }

        // 冲刷待发手札备注（`PATCH /api/v1/tasks/:id`）
        try await flushPendingOnlineNotesPatches(session: session, repo: repo, idMap: crossIDMap)
    }

    private func configureBackgroundSyncTimer() {
        syncTimer?.invalidate()
        syncTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.storageMode == .online, let session = self.authSession else { return }
                // 注意：`pendingOutboxCount` 仅统计 `is_permanent_error == 0` 的可重试项，永久错误已被隔离不会引发 15s 死循环重放
                if self.pendingOutboxCount > 0 {
                    await self.triggerSyncNow()
                    return
                }
                if let state = try? await self.apiClient.fetchWorkspaceState(session: session) {
                    if state.revisions["tasks"] != self.lastKnownRemoteTaskRev
                        || state.revisions["calendar"] != self.lastKnownRemoteCalendarRev
                        || state.today != self.todayYMD {
                        await self.triggerSyncNow()
                    }
                }
            }
        }
    }

    // MARK: - v2.2.0 「灵犀理签」批量入签、准点提醒、吉日倒数、四象限调级、ICS 日历与朝夕复盘

    public func openAiComposer(seedText: String = "") {
        aiComposerSeedText = seedText
        isAiComposerOpen = true
    }

    public func loadSavedAiApiKey() -> String {
        KeychainStore.loadAiApiKey() ?? ""
    }

    public func saveAiApiKey(_ rawKey: String) {
        let trimmed = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.deleteAiApiKey()
        } else {
            try? KeychainStore.saveAiApiKey(trimmed)
        }
        objectWillChange.send()
    }

    /// 将「灵犀拟签审阅笺」中用户勾选确认的拟建任务（含嵌套子任务串）批量落库，并生成单张整批可撤销凭条
    @discardableResult
    public func commitProposedBatch(_ drafts: [ProposedTaskDraft]) -> Int {
        var createdIDs: [Int] = []
        let tz = activeTimeZone

        performBatchMutations {
            for item in drafts where item.selected {
                let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if cleanTitle.isEmpty { continue }

                var resolvedListID = item.listId
                if resolvedListID == nil, let fk = item.fruitKind, fk != .lemon {
                    resolvedListID = lists.first(where: { $0.kind.fruit == fk })?.id
                }

                var planISO = item.planISO
                if planISO == nil && item.dueISO == nil {
                    if let (y, m, d) = TimeZoneHelper.parseYMD(selectedDayYMD) {
                        planISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, in: tz))
                    }
                }

                if let parent = createTask(draft: TaskDraft(
                    title: cleanTitle,
                    list_id: resolvedListID,
                    due_at: item.dueISO,
                    plan_at: planISO,
                    reminder_at: item.reminderISO,
                    remind_offset_min: item.remindOffsetMin,
                    priority: item.priority,
                    duration_min: item.durationMin,
                    bucket: .active,
                    tag_names: item.tagNames.isEmpty ? nil : item.tagNames
                )) {
                    createdIDs.append(parent.realTaskID)
                    for sub in item.subtasks {
                        let st = sub.trimmingCharacters(in: .whitespacesAndNewlines)
                        if st.isEmpty { continue }
                        if let child = createTask(draft: TaskDraft(
                            title: st,
                            list_id: resolvedListID,
                            parent_id: parent.realTaskID
                        )) {
                            createdIDs.append(child.realTaskID)
                        }
                    }
                }
            }
        }

        if !createdIDs.isEmpty {
            triggerInkBloom(normX: 0.5, normY: 0.45, colorHex: FruitKind.tanghulu.defaultColorHex)
            let topCount = drafts.filter { $0.selected && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已批量添加 \(topCount) 项待办",
                kind: .batchCreated(taskIDs: createdIDs),
                createdAt: Date()
            ))
        }
        return createdIDs.count
    }

    @discardableResult
    public func commitDecomposedSubtasks(for inputParent: TaskItem, steps: [DecomposeStepItem]) -> Int {
        let parent = (try? activeRepo.fetchTask(byID: inputParent.realTaskID)) ?? inputParent
        var createdIDs: [Int] = []
        for step in steps where step.selected {
            let st = step.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if st.isEmpty { continue }
            if let child = createTask(draft: TaskDraft(
                title: st,
                list_id: parent.list_id,
                parent_id: parent.realTaskID,
                duration_min: step.durationMin
            )) {
                createdIDs.append(child.realTaskID)
            }
        }
        if !createdIDs.isEmpty {
            expandedSubtaskParentIDs.insert(parent.realTaskID)
            reloadAllFromActiveRepo()
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已拆入 \(createdIDs.count) 个子步骤 · \(parent.title)",
                kind: .batchCreated(taskIDs: createdIDs),
                createdAt: Date()
            ))
        }
        return createdIDs.count
    }

    // MARK: - 准点提醒轮询与稍后提醒（Snooze）

    private func configureReminderTimer() {
        reminderTimer?.invalidate()
        checkDueRemindersNow()
        reminderTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkDueRemindersNow()
            }
        }
    }

    public func checkDueRemindersNow(now: Date = Date()) {
        let repo = activeRepo
        guard let dueItems = try? repo.fetchDueUndeliveredReminders(now: now, in: activeTimeZone),
              !dueItems.isEmpty else { return }

        for item in dueItems {
            if let rem = item.reminder_at {
                try? repo.markReminderDelivered(taskID: item.realTaskID, reminderISO: rem)
            }
            if !activeReminderAlerts.contains(where: { $0.realTaskID == item.realTaskID }) {
                activeReminderAlerts.append(item)
            }
            onReminderFired?(item)
        }
    }

    public func snoozeReminder(_ task: TaskItem, minutes: Int, now: Date = Date()) {
        let clamped = max(1, min(24 * 60, minutes))
        let nextISO = TimeZoneHelper.formatISO(now.addingTimeInterval(Double(clamped * 60)))
        activeReminderAlerts.removeAll { $0.realTaskID == task.realTaskID }
        updateTask(task, reminderAt: .some(nextISO), bucket: .active)
    }

    public func snoozeReminderTomorrowMorning(_ task: TaskItem) {
        let tomorrowYMD = TimeZoneHelper.shiftYMD(todayYMD, days: 1)
        guard let (y, m, d) = TimeZoneHelper.parseYMD(tomorrowYMD) else { return }
        let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 9, minute: 0, in: activeTimeZone))
        activeReminderAlerts.removeAll { $0.realTaskID == task.realTaskID }
        updateTask(task, reminderAt: .some(nextISO), bucket: .active)
    }

    public func completeFromReminder(_ task: TaskItem) {
        activeReminderAlerts.removeAll { $0.realTaskID == task.realTaskID }
        if task.status != .done {
            toggleComplete(task)
        }
    }

    public func dismissReminderAlert(taskID: Int) {
        activeReminderAlerts.removeAll { $0.realTaskID == taskID }
    }

    // MARK: - 吉日倒数签管理

    @discardableResult
    public func saveCountdown(
        id: Int? = nil,
        title: String,
        targetYMD: String,
        recurrence: CountdownRecurrence = .none,
        fruitKind: FruitKind = .tanghulu,
        isPinned: Bool = true,
        notes: String = ""
    ) -> CountdownItem? {
        guard TimeZoneHelper.parseYMD(targetYMD) != nil,
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let saved = try? activeRepo.upsertCountdown(
            id: id,
            title: title,
            targetYMD: targetYMD,
            recurrence: recurrence,
            fruitKind: fruitKind,
            isPinned: isPinned,
            notes: notes
        )
        // 严格保证置顶倒数日最多 2 项：新置顶第 3 项时自动取消最早一项非生日置顶，避免列表出现 3 个图钉高亮却只显示 2 项
        if isPinned, let savedID = saved?.id, let all = try? activeRepo.fetchCountdowns() {
            let otherPinned = all.filter { $0.is_pinned && $0.id != savedID }.sorted { lhs, rhs in
                let lb = isRecipientBirthdayCountdown(lhs)
                let rb = isRecipientBirthdayCountdown(rhs)
                if lb != rb { return !lb } // 优先保留生日项，先淘汰普通旧项
                return lhs.id < rhs.id
            }
            if otherPinned.count >= 2 {
                for overflow in otherPinned.prefix(otherPinned.count - 1) {
                    _ = try? activeRepo.upsertCountdown(
                        id: overflow.id,
                        title: overflow.title,
                        targetYMD: overflow.target_ymd,
                        recurrence: overflow.recurrence,
                        fruitKind: overflow.fruit_kind,
                        isPinned: false,
                        notes: overflow.notes
                    )
                }
            }
        }
        reloadAllFromActiveRepo()
        return saved
    }

    public func deleteCountdown(id: Int) {
        try? activeRepo.deleteCountdown(id: id)
        reloadAllFromActiveRepo()
    }

    @discardableResult
    public func pinTaskAsCountdown(_ task: TaskItem) -> CountdownItem? {
        let target = TimeZoneHelper.ymd(of: task.due_at ?? task.plan_at, in: activeTimeZone) ?? selectedDayYMD
        return saveCountdown(
            title: task.title,
            targetYMD: target,
            recurrence: .none,
            fruitKind: task.fruitKind ?? .tanghulu,
            isPinned: true,
            notes: task.notes
        )
    }

    // MARK: - 科学四象限跨宫格拖拽调级与时长拉伸

    @discardableResult
    public func moveTaskToQuadrant(_ inputTask: TaskItem, quadrant: EisenhowerQuadrant) -> Bool {
        if inputTask.isSyntheticCompletionRow { return false }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        let tz = activeTimeZone
        let current = EisenhowerQuadrant.classify(task: task, todayYMD: todayYMD, in: tz)
        if current == quadrant { return false }

        var hh = 9, mm = 0
        if let eff = task.effectiveISO, let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            hh = wp.hour
            mm = wp.minute
        }

        func makeISO(forYMD ymd: String) -> String? {
            guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return nil }
            return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
        }

        let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz)
        let dueYMD = TimeZoneHelper.ymd(of: task.due_at, in: tz)
        let anchorDayYMD = max(todayYMD, selectedDayYMD)
        var nextPriority = task.priority
        var nextListID = task.list_id
        var nextPlan = task.plan_at
        var nextDue = task.due_at

        switch quadrant {
        case .urgentImportant:
            nextPriority = 2
            if task.recur == nil && (effYMD == nil || effYMD! > todayYMD), let iso = makeISO(forYMD: todayYMD) {
                if task.due_at != nil { nextDue = iso } else { nextPlan = iso }
            }
        case .notUrgentImportant:
            nextPriority = 1
            if task.recur == nil {
                let targetDay = (effYMD != nil && effYMD! >= todayYMD) ? effYMD! : anchorDayYMD
                if let iso = makeISO(forYMD: targetDay) {
                    nextPlan = iso
                    if dueYMD != nil && dueYMD! <= todayYMD {
                        nextDue = nil
                    }
                }
            }
        case .urgentNotImportant:
            nextPriority = 0
            if task.recur == nil && task.fruitKind == .tanghulu {
                nextListID = lists.first(where: { $0.kind == .bread })?.id ?? nextListID
            }
            if task.recur == nil, let iso = makeISO(forYMD: todayYMD) {
                nextDue = iso
            }
        case .routine:
            nextPriority = 0
            if task.recur == nil && task.fruitKind == .tanghulu {
                nextListID = lists.first(where: { $0.kind == .bread })?.id ?? nextListID
            }
            if task.recur == nil {
                let targetDay = (effYMD != nil && effYMD! >= todayYMD) ? effYMD! : anchorDayYMD
                if let iso = makeISO(forYMD: targetDay) {
                    nextPlan = iso
                    if dueYMD != nil && dueYMD! <= todayYMD {
                        nextDue = nil
                    }
                }
            }
        }

        let nextEff = nextPlan ?? nextDue
        let shiftedRem: String?? = (nextEff != task.effectiveISO)
            ? computeShiftedReminderISO(for: task, nextEffectiveISO: nextEff, in: tz)
            : nil

        let snapshots = makeMutationSnapshotsForListChange(task, nextListID: nextListID)
        updateTask(
            task,
            listID: .some(nextListID),
            priority: nextPriority,
            planAt: .some(nextPlan),
            dueAt: .some(nextDue),
            reminderAt: shiftedRem,
            bucket: .active
        )
        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已移入「\(quadrant.title)」· \(task.title)",
            kind: .batchMutated(snapshots: snapshots),
            createdAt: Date()
        ))
        return true
    }

    public func resizeTaskDuration(_ inputTask: TaskItem, minutes: Int) {
        if inputTask.isSyntheticCompletionRow { return }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        let clamped = max(15, min(360, ((minutes + 7) / 15) * 15))
        if task.duration_min == clamped { return }
        let snapshot = makeMutationSnapshot(for: task)
        updateTask(task, durationMin: .some(clamped))
        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已调整时长为 \(clamped) 分钟 · \(task.title)",
            kind: .batchMutated(snapshots: [snapshot]),
            createdAt: Date()
        ))
    }

    // MARK: - 外部 ICS 日历订阅与本地导入

    private func recomputeSubscribedCalendarEvents(in tz: TimeZone) {
        guard !calendarSubscriptions.isEmpty else {
            selectedDayIcsEvents = []
            monthIcsEventsByDay = [:]
            lastIcsCacheKey = nil
            return
        }
        let firstGridDay = monthGridDays.first ?? TimeZoneHelper.shiftYMD(selectedDayYMD, days: -15)
        let lastGridDay = monthGridDays.last ?? TimeZoneHelper.shiftYMD(selectedDayYMD, days: 30)
        let subStamp = calendarSubscriptions.map { s in
            "\(s.id):\(s.color):\(s.name):\(s.last_fetched_at ?? ""):\(s.raw_ics_cache?.count ?? 0):\(s.raw_ics_cache?.hashValue ?? 0)"
        }.joined(separator: ";")
        let nextCacheKey = "\(tz.identifier)|\(firstGridDay)|\(lastGridDay)|\(subStamp)"

        if nextCacheKey == lastIcsCacheKey {
            selectedDayIcsEvents = (monthIcsEventsByDay[selectedDayYMD] ?? []).sorted { a, b in
                if a.all_day != b.all_day { return a.all_day }
                return a.start_iso < b.start_iso
            }
            return
        }

        guard let (fy, fm, fd) = TimeZoneHelper.parseYMD(firstGridDay),
              let (ly, lm, ld) = TimeZoneHelper.parseYMD(lastGridDay) else { return }
        let winStart = TimeZoneHelper.instant(year: fy, month: fm, day: fd, hour: 0, minute: 0, in: tz).addingTimeInterval(-86400)
        let winEnd = TimeZoneHelper.instant(year: ly, month: lm, day: ld, hour: 23, minute: 59, in: tz).addingTimeInterval(86400 * 2)

        var allEvents: [SubscribedCalendarEvent] = []
        for sub in calendarSubscriptions {
            guard let raw = sub.raw_ics_cache, !raw.isEmpty else { continue }
            let parsed = IcsAndTimelineLayoutEngine.parseIcsEvents(
                icsText: raw,
                subID: sub.id,
                sourceName: sub.name,
                color: sub.color,
                windowStart: winStart,
                windowEnd: winEnd,
                fallbackTimeZone: tz
            )
            allEvents.append(contentsOf: parsed)
        }

        var byDay: [String: [SubscribedCalendarEvent]] = [:]
        for ev in allEvents {
            if ev.all_day {
                let startDay = String(ev.start_iso.prefix(10))
                let endExclDay = String(ev.end_iso.prefix(10))
                var cur = startDay
                var guardSteps = 0
                while (cur < endExclDay || (cur == startDay && endExclDay <= startDay)) && guardSteps < 60 {
                    byDay[cur, default: []].append(ev)
                    cur = TimeZoneHelper.shiftYMD(cur, days: 1)
                    guardSteps += 1
                    if endExclDay <= startDay { break }
                }
            } else if let sDt = TimeZoneHelper.parseISO(ev.start_iso, defaultTimeZone: tz),
                      let eDt = TimeZoneHelper.parseISO(ev.end_iso, defaultTimeZone: tz) {
                let sDay = TimeZoneHelper.wallParts(of: sDt, in: tz).ymd
                let eDay = TimeZoneHelper.wallParts(of: eDt > sDt ? eDt.addingTimeInterval(-1) : sDt, in: tz).ymd
                var cur = sDay
                var guardSteps = 0
                while cur <= eDay && guardSteps < 60 {
                    byDay[cur, default: []].append(ev)
                    cur = TimeZoneHelper.shiftYMD(cur, days: 1)
                    guardSteps += 1
                }
            }
        }
        lastIcsCacheKey = nextCacheKey
        monthIcsEventsByDay = byDay
        selectedDayIcsEvents = (byDay[selectedDayYMD] ?? []).sorted { a, b in
            if a.all_day != b.all_day { return a.all_day }
            return a.start_iso < b.start_iso
        }
    }

    public func importLocalIcsContent(icsText: String, name: String, color: String = "#3B6E8C") {
        let nowISO = TimeZoneHelper.formatISO(Date())
        _ = try? activeRepo.upsertCalendarSubscription(
            url: "local://\(name)",
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "本地导入日历" : name,
            color: color,
            rawIcsCache: String(icsText.prefix(5 * 1024 * 1024)),
            lastFetchedAt: nowISO,
            lastError: nil
        )
        reloadAllFromActiveRepo()
    }

    public func addAndFetchCalendarSubscription(url rawURL: String, name: String, color: String = "#C8362B") async -> String? {
        let normURL = IcsAndTimelineLayoutEngine.normalizeSubscriptionURL(rawURL)
        guard let url = URL(string: normURL), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return "请输入合法的 https:// 或 webcal:// 日历订阅链接"
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? (url.host ?? "订阅日历") : name.trimmingCharacters(in: .whitespacesAndNewlines)
        var remoteSubID: Int?
        if storageMode == .online, let session = authSession {
            if let createdRemote = try? await apiClient.createCalendarSubscription(session: session, url: normURL, name: cleanName, color: color) {
                remoteSubID = createdRemote.id
            }
        }
        guard let sub = try? activeRepo.upsertCalendarSubscription(remoteID: remoteSubID, url: normURL, name: cleanName, color: color) else {
            return "保存日历订阅失败"
        }
        let err = await fetchSingleSubscriptionIcs(sub)
        reloadAllFromActiveRepo()
        return err
    }

    public func refreshCalendarSubscriptions() async {
        let subs = (try? activeRepo.fetchCalendarSubscriptions()) ?? []
        for sub in subs where !sub.url.hasPrefix("local://") {
            _ = await fetchSingleSubscriptionIcs(sub)
        }
        reloadAllFromActiveRepo()
    }

    private func fetchSingleSubscriptionIcs(_ sub: CalendarSubscription, targetRepo: LocalTaskRepository? = nil) async -> String? {
        let repo = targetRepo ?? activeRepo
        guard let url = URL(string: sub.url) else { return "无效链接" }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let err = "拉取失败（HTTP \(http.statusCode)）"
                _ = try? repo.upsertCalendarSubscription(id: sub.id, remoteID: sub.remote_id, url: sub.url, name: sub.name, color: sub.color, lastError: err)
                return err
            }
            let capped = data.prefix(5 * 1024 * 1024)
            let text = String(data: capped, encoding: .utf8) ?? String(decoding: capped, as: UTF8.self)
            _ = try? repo.upsertCalendarSubscription(
                id: sub.id,
                remoteID: sub.remote_id,
                url: sub.url,
                name: sub.name,
                color: sub.color,
                rawIcsCache: text,
                lastFetchedAt: TimeZoneHelper.formatISO(Date()),
                lastError: nil
            )
            return nil
        } catch {
            let err = "拉取异常：\(error.localizedDescription)"
            _ = try? repo.upsertCalendarSubscription(id: sub.id, remoteID: sub.remote_id, url: sub.url, name: sub.name, color: sub.color, lastError: err)
            return err
        }
    }

    public func removeCalendarSubscription(id: Int) {
        let existing = (try? activeRepo.fetchCalendarSubscriptions())?.first(where: { $0.id == id })
        try? activeRepo.deleteCalendarSubscription(id: id)
        if storageMode == .online, let session = authSession, let rid = existing?.remote_id {
            Task { try? await self.apiClient.deleteCalendarSubscription(session: session, remoteID: rid) }
        }
        reloadAllFromActiveRepo()
    }

    // MARK: - 朝夕理签：一键采纳晨间时间盒 & 晚间「夕拾复盘笺」顺延归档

    @discardableResult
    public func applyDailyPlanSlots(_ slots: [DailyPlanSlot], dateYMD: String) -> Int {
        guard let (y, m, d) = TimeZoneHelper.parseYMD(dateYMD) else { return 0 }
        let tz = activeTimeZone
        let repo = activeRepo
        var snapshots: [TaskMutationSnapshot] = []

        performBatchMutations {
            for slot in slots where slot.selected {
                guard let tid = slot.taskId,
                      let task = try? repo.fetchTask(byID: tid),
                      task.recur == nil else { continue }

                let sParts = slot.startHM.split(separator: ":")
                let eParts = slot.endHM.split(separator: ":")
                guard sParts.count >= 2, let sh = Int(sParts[0]), let sm = Int(sParts[1]) else { continue }
                var dur = task.duration_min ?? 30
                if eParts.count >= 2, let eh = Int(eParts[0]), let em = Int(eParts[1]) {
                    let diff = (eh * 60 + em) - (sh * 60 + sm)
                    if diff >= 15 && diff <= 360 { dur = diff }
                }

                snapshots.append(makeMutationSnapshot(for: task))

                let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: sh, minute: sm, in: tz))
                let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)
                if task.due_at != nil {
                    updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, durationMin: .some(dur), bucket: .active)
                } else {
                    updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, durationMin: .some(dur), bucket: .active)
                }
            }
        }

        if !snapshots.isEmpty {
            calendarDisplayMode = .daylightTimeline
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已更新 \(snapshots.count) 项今日时间安排",
                kind: .batchMutated(snapshots: snapshots),
                createdAt: Date()
            ))
        }
        return snapshots.count
    }

    @discardableResult
    public func saveEveningReview(
        dayYMD: String,
        reflectionText: String,
        deferRemainingToTomorrow: Bool
    ) -> Int {
        let tz = activeTimeZone
        var snapshots: [TaskMutationSnapshot] = []
        let tomorrowYMD = TimeZoneHelper.shiftYMD(todayYMD, days: 1)

        if deferRemainingToTomorrow, let (ty, tm, td) = TimeZoneHelper.parseYMD(tomorrowYMD) {
            let candidates = selectedDayTasks.filter {
                $0.status == .pending && $0.parent_id == nil && !$0.isSyntheticCompletionRow && $0.recur == nil
            }
            performBatchMutations {
                for task in candidates {
                    snapshots.append(makeMutationSnapshot(for: task))
                    var hh = 9, mm = 0
                    if let eff = task.effectiveISO, let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: tz) {
                        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
                        hh = wp.hour
                        mm = wp.minute
                    }
                    let nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: hh, minute: mm, in: tz))
                    let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)
                    if task.due_at != nil {
                        updateTask(task, dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
                    } else {
                        updateTask(task, planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
                    }
                }
            }
            if !snapshots.isEmpty {
                pushUndoTicket(UndoTicket(
                    id: UUID().uuidString,
                    message: "已将 \(snapshots.count) 项未完待办顺延到明天",
                    kind: .batchMutated(snapshots: snapshots),
                    createdAt: Date()
                ))
            }
        }

        let doneCount = selectedDayTasks.filter { $0.status == .done }.count
        let savedFocus = (try? activeRepo.fetchDailyReview(for: dayYMD))?.focus_minutes ?? 0
        let activeElapsed = (dayYMD == todayYMD && isFocusLocked)
            ? max(0, activeFocusSessionMinutes - focusRemainingSeconds / 60)
            : 0
        _ = try? activeRepo.saveDailyReview(
            dayYMD: dayYMD,
            reflectionText: reflectionText.trimmingCharacters(in: .whitespacesAndNewlines),
            completedCount: doneCount,
            focusMinutes: max(savedFocus, savedFocus + (savedFocus == 0 ? activeElapsed : 0)),
            deferredCount: snapshots.count
        )
        reloadAllFromActiveRepo()
        return snapshots.count
    }

    // MARK: - v2.3.0 「四果百戏 · 专属微工坊」快照推演与专属交互动作

    private func recomputeFourFruitAtelierSnapshots(
        repo: LocalTaskRepository,
        in tz: TimeZone,
        subMap: inout [Int: [TaskItem]]
    ) {
        // 1. 糖葫芦 · 串签坊与收签陈列架
        sealedSkewers = (try? repo.fetchSealedSkewers(limit: 12, in: tz)) ?? []
        let allChains = (try? repo.fetchAllChainGroups(forFruit: .tanghulu)) ?? []
        tanghuluChainGroups = allChains.filter { group in
            group.contains { $0.status == .pending && $0.bucket == .active } ||
            group.contains { TimeZoneHelper.ymd(of: $0.completed_at, in: tz) == selectedDayYMD }
        }
        let chainedIDs = Set(tanghuluChainGroups.flatMap { $0.map(\.id) })
        let allHawActive = (try? repo.fetchActiveTasksInFruitList(.tanghulu, todayYMD: todayYMD, in: tz)) ?? []
        let projects = allHawActive.filter { task in
            if chainedIDs.contains(task.id) { return false }
            if task.status == .pending { return true }
            return TimeZoneHelper.ymd(of: task.completed_at, in: tz) == selectedDayYMD
        }
        tanghuluProjectTasks = projects
        let missingHawParents = projects
            .filter { subMap[$0.id] == nil && ($0.subtasks.total > 0 || expandedSubtaskParentIDs.contains($0.id)) }
            .map(\.id)
        if !missingHawParents.isEmpty, let batchSubs = try? repo.fetchSubtasksMap(parentIDs: missingHawParents) {
            for (k, v) in batchSubs { subMap[k] = v }
        }

        // 2. 网球 · 14 日对打回合球场与待定拍发球舱
        let windowStartYMD = TimeZoneHelper.shiftYMD(todayYMD, days: -13)
        let streakLookbackYMD = TimeZoneHelper.shiftYMD(todayYMD, days: -60)
        let dayYMDs14 = (0..<14).map { TimeZoneHelper.shiftYMD(todayYMD, days: $0 - 13) }
        let recentCompletionMap = (try? repo.fetchRecentCompletionDaysByTask(sinceYMD: streakLookbackYMD, in: tz)) ?? [:]
        let allTennisActive = (try? repo.fetchActiveTasksInFruitList(.tennis, todayYMD: todayYMD, in: tz)) ?? []

        unruledTennisTasks = allTennisActive.filter { $0.status == .pending && $0.recur == nil }
        if let pid = pendingServeRuleTaskID, !unruledTennisTasks.contains(where: { $0.realTaskID == pid }) {
            pendingServeRuleTaskID = nil
        }

        let recurringTennis = allTennisActive.filter { $0.recur != nil && ($0.status == .pending || TimeZoneHelper.ymd(of: $0.completed_at, in: tz) == todayYMD) }
        var courtItems: [TennisCourtItemSnapshot] = []
        var pendingTodayBalls = 0
        var returnedTodayBalls = 0
        var bestRally = 0

        for task in recurringTennis {
            guard let rule = task.recur else { continue }
            let rawDoneSet = recentCompletionMap[task.id] ?? []
            let returnedToday = rawDoneSet.contains(todayYMD)
            let dueYMD = TimeZoneHelper.ymd(of: task.due_at ?? task.plan_at, in: tz)
            let isDueTodayOrEarlier = (task.status == .pending && dueYMD != nil && dueYMD! <= todayYMD)

            if returnedToday { returnedTodayBalls += 1 }
            if isDueTodayOrEarlier && !returnedToday { pendingTodayBalls += 1 }

            var candidateStarts = [
                TimeZoneHelper.ymd(of: rule.anchor, in: tz),
                dueYMD,
                rawDoneSet.min()
            ].compactMap { $0 }
            if storageMode == .online, (task.streak ?? 0) > 0 {
                candidateStarts.append(windowStartYMD)
            }
            let activeSinceYMD = candidateStarts.min() ?? todayYMD
            let seedISO = task.due_at ?? task.plan_at ?? TimeZoneHelper.formatISO(Date())
            let scheduledSet = RecurrenceEngine.scheduledDayKeys(
                rule: rule,
                seedISO: seedISO,
                fromYMD: windowStartYMD,
                toYMD: todayYMD,
                activeSinceYMD: activeSinceYMD,
                in: tz
            )

            var effectiveDoneSet = rawDoneSet
            if storageMode == .online, let onlineStreak = task.streak, onlineStreak > 0 {
                var remainingInferred = onlineStreak - (effectiveDoneSet.contains(todayYMD) ? 1 : 0)
                for pastDay in dayYMDs14.dropLast().reversed() {
                    if remainingInferred <= 0 { break }
                    if effectiveDoneSet.contains(pastDay) {
                        remainingInferred -= 1
                    } else if scheduledSet.contains(pastDay) {
                        effectiveDoneSet.insert(pastDay)
                        remainingInferred -= 1
                    }
                }
            }

            var cells: [VolleyCellState] = []
            for dYMD in dayYMDs14 {
                if effectiveDoneSet.contains(dYMD) {
                    cells.append(.returned)
                } else if dYMD == todayYMD {
                    cells.append(isDueTodayOrEarlier ? .pendingToday : .rest)
                } else if dYMD < activeSinceYMD {
                    cells.append(.rest)
                } else {
                    cells.append(scheduledSet.contains(dYMD) ? .missed : .rest)
                }
            }

            var trailingReturns = 0
            for state in cells.reversed() {
                if state == .returned {
                    trailingReturns += 1
                } else if state == .rest || state == .pendingToday {
                    continue
                } else {
                    break
                }
            }
            let liveStreak = effectiveLiveStreak(for: task, recentCompletionMap: recentCompletionMap, todayYMD: todayYMD, in: tz)
            let rally = max(liveStreak, trailingReturns)
            bestRally = max(bestRally, rally)

            let nextServeText: String
            if returnedToday {
                nextServeText = Self.formatServeMomentLabel(iso: task.due_at ?? task.plan_at, todayYMD: todayYMD, in: tz, prefix: "下次重复：")
            } else if isDueTodayOrEarlier {
                let hm = Self.wallClockHMIfExplicit(iso: task.due_at ?? task.plan_at, in: tz)
                nextServeText = hm.map { "今日待完成 \($0)" } ?? "今日待完成"
            } else {
                nextServeText = Self.formatServeMomentLabel(iso: task.due_at ?? task.plan_at, todayYMD: todayYMD, in: tz, prefix: "下次重复：")
            }

            var displayTask = task
            displayTask.streak = rally > 0 ? rally : nil
            courtItems.append(TennisCourtItemSnapshot(
                task: displayTask,
                cells14Days: cells,
                dayYMDs14: dayYMDs14,
                nextServeLabel: nextServeText,
                currentRally: rally,
                isReturnedToday: returnedToday
            ))
        }
        tennisCourtSnapshots = courtItems
        tennisTodayPendingCount = pendingTodayBalls
        tennisTodayReturnedCount = returnedTodayBalls
        tennisBestRally = bestRally

        // 3. 面包 · 早/午/晚三炉烘焙托盘与七片金黄整炉
        let allBreadActive = (try? repo.fetchActiveTasksInFruitList(.bread, todayYMD: todayYMD, in: tz)) ?? []
        let dayBreadTasks = selectedDayTasks.filter { $0.list?.kind == .bread }.map { item -> TaskItem in
            var copy = item
            let live = effectiveLiveStreak(for: item, recentCompletionMap: recentCompletionMap, todayYMD: todayYMD, in: tz)
            copy.streak = live > 0 ? live : nil
            return copy
        }
        let bakedTodayCount = todayTasks.filter { $0.list?.kind == .bread && $0.status == .done }.count
        let liveBreadStreaks = allBreadActive.map {
            effectiveLiveStreak(for: $0, recentCompletionMap: recentCompletionMap, todayYMD: todayYMD, in: tz)
        }
        let rawMaxStreak = liveBreadStreaks.max() ?? 0
        let maxStreak = max(rawMaxStreak, bakedTodayCount > 0 ? 1 : 0)
        let sliceLit: Int
        if maxStreak <= 0 {
            sliceLit = 0
        } else if maxStreak % 7 == 0 {
            sliceLit = 7
        } else {
            sliceLit = maxStreak % 7
        }
        let totalLoaves = allBreadActive.reduce(0) { $0 + (($1.streak ?? 0) / 7) }

        var morning: [TaskItem] = []
        var noon: [TaskItem] = []
        var evening: [TaskItem] = []
        for bt in dayBreadTasks {
            switch BreadOvenBatch.classify(task: bt, in: tz) {
            case .morningOven: morning.append(bt)
            case .noonOven: noon.append(bt)
            case .eveningOven: evening.append(bt)
            }
        }
        breadBakerySnapshot = BreadBakerySnapshot(
            maxDailyStreak: maxStreak,
            sliceLitCount: sliceLit,
            totalBakedLoaves: totalLoaves,
            morningTasks: morning,
            noonTasks: noon,
            eveningTasks: evening
        )

        // 4. 柠檬 · 全局酸度计与鲜榨破冰队列（排除 `someday` 搁置项与已改期至明日及以后的非酸任务）
        let explicitLemonPending = ((try? repo.fetchActiveTasksInFruitList(.lemon, todayYMD: todayYMD, in: tz)) ?? [])
            .filter { item in
                guard item.status == .pending && item.bucket == .active else { return false }
                if let effYMD = TimeZoneHelper.ymd(of: item.effectiveISO, in: tz), effYMD > todayYMD {
                    return false
                }
                return true
            }
        var seenSourIDs = Set<Int>()
        var mergedSour: [TaskItem] = []
        for item in (overdueTriageQueue + explicitLemonPending) {
            if seenSourIDs.insert(item.realTaskID).inserted {
                mergedSour.append(item)
            }
        }

        var totalAcid = 0
        var oldestDays = 0
        var oldestTitle: String?
        let sortedSour = mergedSour.sorted { a, b in
            let aDays = Self.overdueDays(for: a, todayYMD: todayYMD, in: tz)
            let bDays = Self.overdueDays(for: b, todayYMD: todayYMD, in: tz)
            if aDays != bDays { return aDays > bDays }
            return a.priority > b.priority
        }
        for st in sortedSour {
            let od = Self.overdueDays(for: st, todayYMD: todayYMD, in: tz)
            totalAcid += (od > 0 ? min(14, od) : 1)
            if od >= oldestDays && oldestTitle == nil {
                oldestDays = od
                oldestTitle = st.title
            }
        }
        let missingSourParents = sortedSour
            .filter { subMap[$0.id] == nil && ($0.subtasks.total > 0 || expandedSubtaskParentIDs.contains($0.id)) }
            .map(\.id)
        if !missingSourParents.isEmpty, let batchSourSubs = try? repo.fetchSubtasksMap(parentIDs: missingSourParents) {
            for (k, v) in batchSourSubs { subMap[k] = v }
        }
        let acidLevel: String
        switch totalAcid {
        case 0: acidLevel = "没有过期事项"
        case 1...5: acidLevel = "少量过期"
        case 6...15: acidLevel = "多项过期"
        default: acidLevel = "建议优先处理"
        }
        lemonAciditySnapshot = LemonAciditySnapshot(
            totalAcidDegrees: totalAcid,
            sourTaskCount: sortedSour.count,
            oldestSourTaskTitle: oldestTitle,
            oldestOverdueDays: oldestDays,
            levelLabel: acidLevel,
            sortedSourTasks: sortedSour
        )
    }

    private static func overdueDays(for task: TaskItem, todayYMD: String, in tz: TimeZone) -> Int {
        guard let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: tz) else { return 0 }
        return max(0, TimeZoneHelper.diffDays(from: effYMD, to: todayYMD))
    }

    private static func wallClockHMIfExplicit(iso: String?, in tz: TimeZone) -> String? {
        guard let s = iso, let dt = TimeZoneHelper.parseISO(s, defaultTimeZone: tz) else { return nil }
        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
        if wp.hour == 0 && wp.minute == 0 { return nil }
        return String(format: "%02d:%02d", wp.hour, wp.minute)
    }

    public static func formatServeMomentLabel(iso: String?, todayYMD: String, in tz: TimeZone, prefix: String) -> String {
        guard let s = iso, let dt = TimeZoneHelper.parseISO(s, defaultTimeZone: tz) else {
            return "\(prefix)待定"
        }
        let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
        let hmSuffix = (wp.hour == 0 && wp.minute == 0) ? "" : String(format: " %02d:%02d", wp.hour, wp.minute)
        let delta = TimeZoneHelper.diffDays(from: todayYMD, to: wp.ymd)
        if delta == 0 { return "\(prefix)今日\(hmSuffix)" }
        if delta == 1 { return "\(prefix)明日\(hmSuffix)" }
        if delta == 2 { return "\(prefix)后日\(hmSuffix)" }
        if delta > 2 && delta <= 7, let dNum = TimeZoneHelper.daysFromYMD(wp.ymd) {
            let names = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            let dow = TimeZoneHelper.weekday0Sun(forDays: dNum)
            return "\(prefix)\(names[min(6, max(0, dow))])\(hmSuffix)"
        }
        return String(format: "%@%02d/%02d%@", prefix, wp.month, wp.day, hmSuffix)
    }

    private func effectiveLiveStreak(
        for task: TaskItem,
        recentCompletionMap: [Int: Set<String>],
        todayYMD: String,
        in tz: TimeZone
    ) -> Int {
        guard let stored = task.streak, stored > 0 else { return 0 }
        guard let rule = task.recur, storageMode == .standalone else { return stored }
        let doneDays = recentCompletionMap[task.realTaskID] ?? []
        if doneDays.isEmpty { return 0 }
        if doneDays.contains(todayYMD) { return stored }

        let yesterdayYMD = TimeZoneHelper.shiftYMD(todayYMD, days: -1)
        let lookbackYMD = TimeZoneHelper.shiftYMD(todayYMD, days: -60)
        guard let seedISO = task.due_at ?? task.plan_at else { return stored }
        let activeSince = [
            TimeZoneHelper.ymd(of: rule.anchor, in: tz),
            doneDays.min()
        ].compactMap { $0 }.min() ?? lookbackYMD
        let pastRequired = RecurrenceEngine.scheduledDayKeys(
            rule: rule,
            seedISO: seedISO,
            fromYMD: lookbackYMD,
            toYMD: yesterdayYMD,
            activeSinceYMD: activeSince,
            in: tz
        )
        if let lastRequired = pastRequired.max(), !doneDays.contains(lastRequired) {
            return 0
        }
        return stored
    }

    private static func alignSeedDayToPreset(_ rawYMD: String, preset: TennisServePreset) -> String {
        var cur = rawYMD
        switch preset {
        case .daily, .weeklySameDay:
            return cur
        case .weekdayMonFri:
            for _ in 0..<7 {
                if let d = TimeZoneHelper.daysFromYMD(cur) {
                    let dow = TimeZoneHelper.weekday0Sun(forDays: d)
                    if dow >= 1 && dow <= 5 { return cur }
                }
                cur = TimeZoneHelper.shiftYMD(cur, days: 1)
            }
            return cur
        case .cnWorkday:
            for _ in 0..<30 {
                if CnHolidayCalendar.isWorkday(cur) { return cur }
                cur = TimeZoneHelper.shiftYMD(cur, days: 1)
            }
            return cur
        }
    }

    /// 紧凑态双击/右键竹签果子或点击果袋一键展卷直达对应果子的专属微工坊
    public func enterFruitAtelier(_ fruit: FruitKind, expandStage: Bool = false) {
        if expandStage && desktopStage == .compact {
            desktopStage = .expanded
        }
        primaryTab = .lists
        taskListDisplayMode = .stream
        basketFilter = .fruit(fruit)
        isFruitAtelierActive = true
    }

    /// 获取包含指定任务的整条延续链有序成员（供标题后 `◎●○` 延续链徽标浮层与编辑抽屉使用）
    public func chainMembers(for task: TaskItem) -> [TaskItem] {
        (try? activeRepo.fetchChainMembers(containing: task.realTaskID)) ?? []
    }

    /// 在指定任务所在延续链的**链尾**追加一颗后续任务（严守 `AGENTS.md`：新任务永远接在链的最后一颗后面）
    @discardableResult
    public func appendContinuationTask(after inputSource: TaskItem, title rawTitle: String) -> TaskItem? {
        let clean = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !inputSource.isSyntheticCompletionRow else { return nil }
        let sourceTask = (try? activeRepo.fetchTask(byID: inputSource.realTaskID)) ?? inputSource
        guard sourceTask.parent_id == nil else { return nil }
        let tailID = (try? activeRepo.resolveChainTailID(startingFrom: sourceTask.realTaskID)) ?? sourceTask.realTaskID
        let tailTask = (try? activeRepo.fetchTask(byID: tailID)) ?? sourceTask

        var nextPlanISO: String?
        let tz = activeTimeZone
        if let baseISO = tailTask.effectiveISO, let dt = TimeZoneHelper.parseISO(baseISO, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            let nextDay = TimeZoneHelper.shiftYMD(wp.ymd, days: 1)
            if let (ny, nm, nd) = TimeZoneHelper.parseYMD(nextDay) {
                nextPlanISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: ny, month: nm, day: nd, hour: wp.hour, minute: wp.minute, in: tz))
            }
        } else if let (sy, sm, sd) = TimeZoneHelper.parseYMD(selectedDayYMD) {
            nextPlanISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: sy, month: sm, day: sd, hour: 9, minute: 0, in: tz))
        }

        guard let created = createTask(draft: TaskDraft(
            title: clean,
            list_id: tailTask.list_id,
            prev_id: tailID,
            plan_at: nextPlanISO,
            priority: tailTask.priority,
            bucket: .active
        )) else { return nil }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已添加下一步「\(created.title)」",
            kind: .batchCreated(taskIDs: [created.realTaskID]),
            createdAt: Date()
        ))
        return created
    }

    /// 将当前任务从延续链中断开（若其后还挂着后继，一并安全解开直接后继或独立成篇，支持 Undo）
    public func unlinkTaskFromChain(_ inputTask: TaskItem) {
        guard !inputTask.isSyntheticCompletionRow else { return }
        let members = chainMembers(for: inputTask)
        guard let task = members.first(where: { $0.id == inputTask.realTaskID }), task.chain != nil else { return }
        var snapshots: [TaskMutationSnapshot] = []

        if task.prev_id != nil {
            snapshots.append(makeMutationSnapshot(for: task))
            updateTask(task, prevID: .some(nil))
        }
        if let posIdx = members.firstIndex(where: { $0.id == task.realTaskID }),
           posIdx + 1 < members.count {
            let succ = members[posIdx + 1]
            if succ.prev_id == task.realTaskID {
                snapshots.append(makeMutationSnapshot(for: succ))
                updateTask(succ, prevID: .some(nil))
            }
        }
        if !snapshots.isEmpty {
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已解除步骤关联 · \(task.title)",
                kind: .batchMutated(snapshots: snapshots),
                createdAt: Date()
            ))
        }
    }

    /// 子果上下移动或拖拽重排（更新本地 `sort_order` 并在联机模式下同步调用 `PATCH /api/v1/tasks/reorder`）
    public func reorderSubtasks(parentID: Int, orderedSubtaskIDs: [Int]) {
        try? activeRepo.reorderSubtasks(parentID: parentID, orderedSubtaskIDs: orderedSubtaskIDs)
        reloadAllFromActiveRepo()
        if storageMode == .online, let session = authSession {
            let serverIDs = orderedSubtaskIDs.filter { $0 > 0 }
            if !serverIDs.isEmpty {
                Task {
                    try? await self.apiClient.reorderTasks(session: session, ids: serverIDs)
                }
            }
        }
    }

    /// 糖葫芦「拔签盖『收』印」仪式：完结满串项目，播放 1.4s 竹签抽起 + 朱砂方印落下，并挂入顶部「收签陈列架」
    public func sealTanghuluProject(_ parentTask: TaskItem) {
        guard !parentTask.isSyntheticCompletionRow, parentTask.status == .pending else { return }
        pendingSealPromptTaskID = nil
        let ceremonyTitle = parentTask.title
        activeSealCeremonyTitle = ceremonyTitle
        toggleComplete(parentTask)
        triggerInkBloom(normX: 0.5, normY: 0.36, colorHex: FruitKind.tanghulu.defaultColorHex)

        Task {
            try? await Task.sleep(nanoseconds: 1_450_000_000)
            if self.activeSealCeremonyTitle == ceremonyTitle {
                self.activeSealCeremonyTitle = nil
            }
        }
    }

    public func dismissSealCeremony() {
        activeSealCeremonyTitle = nil
    }

    /// 网球「一键发球定拍器」：为无循环顶层任务赋予每天/工作日/法定工作日/每周循环并对齐首个有效工作日锚点（全程可一键撤销）
    public func applyTennisServePreset(_ inputTask: TaskItem, preset: TennisServePreset) {
        guard !inputTask.isSyntheticCompletionRow else { return }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        guard task.parent_id == nil else { return }
        let tz = activeTimeZone
        let tennisListID = lists.first(where: { $0.kind == .tennis })?.id ?? task.list_id
        let snapshots = makeMutationSnapshotsForListChange(task, nextListID: tennisListID)

        let rawAnchorYMD = max(todayYMD, TimeZoneHelper.ymd(of: task.effectiveISO, in: tz) ?? selectedDayYMD)
        let anchorDayYMD = Self.alignSeedDayToPreset(rawAnchorYMD, preset: preset)
        var hh = 9, mm = 0
        if let eff = task.effectiveISO, let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: tz) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
            if !(wp.hour == 0 && wp.minute == 0) {
                hh = wp.hour
                mm = wp.minute
            }
        }
        let seedDueISO: String
        if let (y, m, d) = TimeZoneHelper.parseYMD(anchorDayYMD) {
            seedDueISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
        } else {
            seedDueISO = TimeZoneHelper.formatISO(Date())
        }

        let rule = preset.makeRule(referenceYMD: anchorDayYMD)
        let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: seedDueISO, in: tz)
        if pendingServeRuleTaskID == task.realTaskID {
            pendingServeRuleTaskID = nil
        }

        updateTask(
            task,
            listID: .some(tennisListID),
            planAt: .some(seedDueISO),
            dueAt: .some(seedDueISO),
            reminderAt: shiftedRem,
            bucket: .active,
            recur: .some(rule)
        )
        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已设为「\(preset.label)」重复 · \(task.title)",
            kind: .batchMutated(snapshots: snapshots),
            createdAt: Date()
        ))
    }

    /// 面包烘焙坊「一键铺入日常口粮配方」（同名口粮若已存在则幂等跳过不重复建）
    @discardableResult
    public func seedBreadStaplePreset(_ preset: BreadStaplePreset) -> TaskItem? {
        let tz = activeTimeZone
        let existingBread = (try? activeRepo.fetchActiveTasksInFruitList(.bread, todayYMD: todayYMD, in: tz)) ?? []
        if let already = existingBread.first(where: { $0.title == preset.title && $0.status == .pending }) {
            return already
        }
        let breadListID = lists.first(where: { $0.kind == .bread })?.id
        let clk = preset.defaultClock
        let targetDay = max(todayYMD, selectedDayYMD)
        var seedISO: String?
        if let (y, m, d) = TimeZoneHelper.parseYMD(targetDay) {
            seedISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: clk.hour, minute: clk.minute, in: tz))
        }
        guard let created = createTask(draft: TaskDraft(
            title: preset.title,
            list_id: breadListID,
            plan_at: seedISO,
            bucket: .active
        )) else { return nil }

        pushUndoTicket(UndoTicket(
            id: UUID().uuidString,
            message: "已添加日常事项「\(preset.title)」",
            kind: .batchCreated(taskIDs: [created.realTaskID]),
            createdAt: Date()
        ))
        return created
    }

    /// 柠檬破冰台「切一刀 · 5 分钟破冰」：自动拆出零压力 5m 起步子任务（已有未完子果则直接复用首颗），可选同步开启 5 分钟破冰微专注（不覆盖用户默认番茄时长偏好）
    @discardableResult
    public func sliceLemonIcebreaker(
        _ inputTask: TaskItem,
        startFiveMinFocus: Bool = false,
        recordUndo: Bool = true
    ) -> TaskItem? {
        guard !inputTask.isSyntheticCompletionRow else { return nil }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        guard task.parent_id == nil else { return nil }
        let existingSubs = (try? activeRepo.fetchSubtasks(parentID: task.realTaskID)) ?? []
        var sliceSub = existingSubs.first(where: { $0.status == .pending })

        if sliceSub == nil {
            let sliceTitle = Self.makeFiveMinuteIcebreakerTitle(for: task.title, notes: task.notes)
            if let created = createTask(draft: TaskDraft(
                title: sliceTitle,
                list_id: task.list_id,
                parent_id: task.realTaskID,
                duration_min: 5,
                bucket: .active
            )) {
                sliceSub = created
                if recordUndo {
                    pushUndoTicket(UndoTicket(
                        id: UUID().uuidString,
                        message: "已拆出 5 分钟第一步 · \(task.title)",
                        kind: .batchCreated(taskIDs: [created.realTaskID]),
                        createdAt: Date()
                    ))
                }
            }
        }

        expandedSubtaskParentIDs.insert(task.realTaskID)
        if startFiveMinFocus, let targetSlice = sliceSub {
            isFocusZipperExpanded = true
            toggleFocusZipper(
                locked: true,
                taskTitle: targetSlice.title,
                taskID: task.realTaskID,
                overrideDurationMinutes: 5
            )
            reloadAllFromActiveRepo()
        } else {
            reloadAllFromActiveRepo()
        }
        return sliceSub
    }

    public static func makeFiveMinuteIcebreakerTitle(for rawTitle: String, notes: String = "") -> String {
        let decomposed = NaturalLanguageBatchEngine.heuristicDecompose(title: rawTitle, notes: notes)
        if let first = decomposed.first {
            let t = first.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && t != rawTitle {
                return t.hasPrefix("先做") ? t : "先做 5 分钟：\(String(t.prefix(24)))"
            }
        }
        let clean = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let short = clean.count > 14 ? "\(clean.prefix(14))…" : clean
        return "先做 5 分钟：\(short)"
    }

    /// 跨区物理「拖入果袋即赋性」：将待办非循环任务拖入任一磨砂果袋，归入清单并赋予该果子的招牌能力（全程单票据原子一键撤销）
    @discardableResult
    public func endowTaskIntoFruitPocket(_ inputTask: TaskItem, targetFruit: FruitKind) -> Bool {
        if inputTask.isSyntheticCompletionRow || inputTask.virtualOccurrence {
            return false
        }
        let task = (try? activeRepo.fetchTask(byID: inputTask.realTaskID)) ?? inputTask
        if task.status != .pending || task.recur != nil || task.parent_id != nil {
            return false
        }
        guard let targetListID = lists.first(where: { $0.kind.fruit == targetFruit })?.id else {
            return false
        }
        let tz = activeTimeZone
        let snapshots = makeMutationSnapshotsForListChange(task, nextListID: targetListID)

        switch targetFruit {
        case .tanghulu:
            updateTask(task, listID: .some(targetListID), bucket: .active)
            expandedSubtaskParentIDs.insert(task.realTaskID)
            reloadAllFromActiveRepo()
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已移到「项目」· \(task.title)",
                kind: .batchMutated(snapshots: snapshots),
                createdAt: Date()
            ))

        case .tennis:
            updateTask(task, listID: .some(targetListID), bucket: .active)
            pendingServeRuleTaskID = task.realTaskID
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已移到「习惯」· 请选择重复周期",
                kind: .batchMutated(snapshots: snapshots),
                createdAt: Date()
            ))

        case .bread:
            let curParts = TimeZoneHelper.wallParts(of: Date(), in: tz)
            var hh = (curParts.hour < 12) ? 8 : (curParts.hour < 18 ? 14 : 20)
            var mm = 30
            if let eff = task.effectiveISO, let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: tz) {
                let wp = TimeZoneHelper.wallParts(of: dt, in: tz)
                if !(wp.hour == 0 && wp.minute == 0) {
                    hh = wp.hour
                    mm = wp.minute
                }
            }
            let targetDay = max(todayYMD, selectedDayYMD)
            var nextISO = task.plan_at ?? task.due_at
            if let (y, m, d) = TimeZoneHelper.parseYMD(targetDay) {
                nextISO = TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: hh, minute: mm, in: tz))
            }
            let shiftedRem = computeShiftedReminderISO(for: task, nextEffectiveISO: nextISO, in: tz)
            if task.due_at != nil {
                updateTask(task, listID: .some(targetListID), dueAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
            } else {
                updateTask(task, listID: .some(targetListID), planAt: .some(nextISO), reminderAt: shiftedRem, bucket: .active)
            }
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已移到「日常」· \(task.title)",
                kind: .batchMutated(snapshots: snapshots),
                createdAt: Date()
            ))

        case .lemon:
            // 无损破冰赋性：绝不覆写原任务的糖葫芦/自建清单 list_id，绝不断开延续链 prev_id，仅确保 active 并拆出 5 分钟第一步！
            let preservedSnapshots = [makeMutationSnapshot(for: task)]
            if task.bucket != .active {
                updateTask(task, bucket: .active)
            }
            var autoCreatedIDs: [Int] = []
            if task.subtasks.total == 0 {
                let existingIds = Set(((try? activeRepo.fetchSubtasks(parentID: task.realTaskID)) ?? []).map(\.realTaskID))
                if let createdSlice = sliceLemonIcebreaker(task, startFiveMinFocus: false, recordUndo: false),
                   !existingIds.contains(createdSlice.realTaskID) {
                    autoCreatedIDs.append(createdSlice.realTaskID)
                }
            } else {
                expandedSubtaskParentIDs.insert(task.realTaskID)
                reloadAllFromActiveRepo()
            }
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已为「\(task.title)」拆出 5 分钟第一步",
                kind: .batchMutated(snapshots: preservedSnapshots, createdTaskIDs: autoCreatedIDs),
                createdAt: Date()
            ))
        }

        triggerInkBloom(normX: 0.5, normY: 0.48, colorHex: targetFruit.defaultColorHex)
        return true
    }

    private func makeMutationSnapshotsForListChange(_ task: TaskItem, nextListID: Int?) -> [TaskMutationSnapshot] {
        var snaps = [makeMutationSnapshot(for: task)]
        if nextListID != task.list_id,
           let succ = try? activeRepo.fetchDirectActiveSuccessor(of: task.realTaskID) {
            snaps.append(makeMutationSnapshot(for: succ))
        }
        return snaps
    }

    private func makeMutationSnapshot(for task: TaskItem) -> TaskMutationSnapshot {
        TaskMutationSnapshot(
            taskID: task.realTaskID,
            prevPlanAt: task.plan_at,
            prevDueAt: task.due_at,
            prevReminderAt: task.reminder_at,
            prevBucket: task.bucket,
            prevPriority: task.priority,
            prevListID: task.list_id,
            prevDurationMin: task.duration_min,
            prevRecur: task.recur,
            prevPrevID: task.prev_id
        )
    }

    // MARK: - v2.4.0-birthday 生辰特制版礼匣编排、金粉礼花与微仪式签

    public var isTodayRecipientBirthday: Bool {
        birthdayProfile.isBirthday(ymd: todayYMD)
    }

    public var isSelectedDayRecipientBirthday: Bool {
        birthdayProfile.isBirthday(ymd: selectedDayYMD)
    }

    public func isRecipientBirthday(ymd: String) -> Bool {
        birthdayProfile.isBirthday(ymd: ymd)
    }

    public func isRecipientBirthdayCountdown(_ item: CountdownItem) -> Bool {
        item.title == birthdayProfile.countdownTitle
            || item.notes.contains("[birthday-gift]")
    }

    public func triggerBirthdaySparkleBurst(normX: Double, normY: Double, colorHex: String = "#D49B38") {
        if ambientVisualIntensity == .subtle { return }
        let burst = InkBloomBurst(normX: normX, normY: normY, colorHex: colorHex)
        birthdaySparkleBursts.append(burst)
        if birthdaySparkleBursts.count > 8 {
            birthdaySparkleBursts.removeFirst(birthdaySparkleBursts.count - 8)
        }
        let bid = burst.id
        Task {
            try? await Task.sleep(nanoseconds: 720_000_000)
            self.birthdaySparkleBursts.removeAll { $0.id == bid }
        }
    }

    /// 生辰特制版首次启动与生辰当日自动礼匣引导（幂等无副作用）
    public func bootstrapBirthdaySpecialEditionIfNeeded() {
        // 每次启动均校准置顶倒数签至写死的 12 月 26 日（自动将旧库残留的 12-22 平滑修正为 12-26）
        birthdayProfile = .embeddedGift
        ensurePinnedBirthdayCountdown()

        if !defaults.bool(forKey: Keys.birthdayThemeInitialized) {
            defaults.set(true, forKey: Keys.birthdayThemeInitialized)
            themeStyle = .festiveGilded
            desktopStage = .expanded
            // 默认收拢 6×7 月历为单行周历，避免月历叠加任务列表把窗口拉成冗长窄条
            isExpandedCalendarCollapsed = true
        }

        let unsealedOnce = defaults.bool(forKey: Keys.birthdayUnsealedOnce)
        let lastAutoYMD = defaults.string(forKey: Keys.birthdayLastAutoPlayedYMD)
        let shouldAutoCelebrateToday = !unsealedOnce || (isTodayRecipientBirthday && lastAutoYMD != todayYMD)

        if shouldAutoCelebrateToday {
            refreshStalePendingBirthdayRitualsToToday()
        }

        if !defaults.bool(forKey: Keys.birthdayRitualsSeeded) || (isTodayRecipientBirthday && lastAutoYMD != todayYMD) {
            defaults.set(true, forKey: Keys.birthdayRitualsSeeded)
            _ = seedBirthdayRitualTasks(force: false)
        }

        if shouldAutoCelebrateToday {
            defaults.set(todayYMD, forKey: Keys.birthdayLastAutoPlayedYMD)
            stageBeforeBirthdayCeremony = nil
            presentBirthdayOpeningCeremony()
        }
    }

    private func refreshStalePendingBirthdayRitualsToToday() {
        let tz = activeTimeZone
        guard let (ty, tm, td) = TimeZoneHelper.parseYMD(todayYMD) else { return }
        let seedMap = Dictionary(uniqueKeysWithValues: birthdayProfile.ritualSeeds.map { ($0.title, $0) })
        let candidates = overdueTriageQueue.filter { $0.status == .pending && seedMap[$0.title] != nil }
        guard !candidates.isEmpty else { return }
        for item in candidates {
            guard let seed = seedMap[item.title] else { continue }
            let nextISO = TimeZoneHelper.formatISO(
                TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: seed.hour, minute: seed.minute, in: tz)
            )
            _ = try? activeRepo.updateTask(
                id: item.realTaskID,
                patch: LocalTaskRepository.TaskPatch(due_at: .some(nextISO), plan_at: .some(nextISO))
            )
        }
        reloadAllFromActiveRepo()
    }

    public func ensurePinnedBirthdayCountdown() {
        let target = birthdayProfile.anchorTargetYMD(referenceTodayYMD: todayYMD)
        if let existing = countdowns.first(where: { isRecipientBirthdayCountdown($0) }) {
            if existing.target_ymd != target || !existing.is_pinned || existing.recurrence != .yearly {
                _ = saveCountdown(
                    id: existing.id,
                    title: birthdayProfile.countdownTitle,
                    targetYMD: target,
                    recurrence: .yearly,
                    fruitKind: .tanghulu,
                    isPinned: true,
                    notes: "[birthday-gift] \(birthdayProfile.scrollHeadline)"
                )
            }
        } else {
            _ = saveCountdown(
                title: birthdayProfile.countdownTitle,
                targetYMD: target,
                recurrence: .yearly,
                fruitKind: .tanghulu,
                isPinned: true,
                notes: "[birthday-gift] \(birthdayProfile.scrollHeadline)"
            )
        }
    }

    public func updateBirthdayMonthDay(month: Int, day: Int) {
        let nextProfile = birthdayProfile.withMonthDay(month: month, day: day)
        birthdayProfile = nextProfile
        defaults.set(nextProfile.birthdayMonth, forKey: Keys.birthdayCustomMonth)
        defaults.set(nextProfile.birthdayDay, forKey: Keys.birthdayCustomDay)
        ensurePinnedBirthdayCountdown()
        reloadAllFromActiveRepo()
    }

    public func presentBirthdayOpeningCeremony() {
        if desktopStage != .expanded {
            if stageBeforeBirthdayCeremony == nil && (desktopStage == .compact || desktopStage == .edgeRibbon) {
                stageBeforeBirthdayCeremony = desktopStage
            }
            desktopStage = .expanded
        }
        isBirthdayCeremonyPresented = true
    }

    public func replayBirthdayOpeningCeremony() {
        presentBirthdayOpeningCeremony()
    }

    public func dismissBirthdayOpeningCeremony(markUnsealed: Bool = true) {
        if markUnsealed {
            defaults.set(true, forKey: Keys.birthdayUnsealedOnce)
            defaults.set(todayYMD, forKey: Keys.birthdayLastAutoPlayedYMD)
        }
        isBirthdayCeremonyPresented = false
        if let prevStage = stageBeforeBirthdayCeremony {
            stageBeforeBirthdayCeremony = nil
            desktopStage = prevStage
        }
        triggerBirthdaySparkleBurst(normX: 0.50, normY: 0.34, colorHex: "#F3CF7A")
    }

    /// 供送礼前自检：一键重封生辰礼匣（恢复默认「庆生洒金」主题、精巧展卷尺寸，并将礼匣重置为下次打开即自动拆封态）
    public func resealBirthdayGiftForFirstOpen(presentImmediately: Bool = false) {
        defaults.set(false, forKey: Keys.birthdayUnsealedOnce)
        defaults.set(false, forKey: Keys.birthdayRitualsSeeded)
        defaults.removeObject(forKey: Keys.birthdayLastAutoPlayedYMD)
        defaults.set(true, forKey: Keys.birthdayThemeInitialized)
        stageBeforeBirthdayCeremony = nil
        themeStyle = .festiveGilded
        desktopStage = .expanded
        popoverStage = .compact
        isExpandedCalendarCollapsed = true
        ensurePinnedBirthdayCountdown()
        if presentImmediately {
            isBirthdayCeremonyPresented = true
        }
    }

    /// 幂等铺入 4 条「生辰一日微仪式签」（按今日待办 ∪ 已完成去重，不强行撑开子任务树以免拉长列表）
    @discardableResult
    public func seedBirthdayRitualTasks(force: Bool = true) -> Int {
        let tz = activeTimeZone
        let todayAllTitles = Set(todayTasks.map(\.title))
        let pendingTitles = Set((todayTasks + selectedDayTasks).filter { $0.status == .pending }.map(\.title))
        let blockedTitles = force ? pendingTitles.union(todayTasks.filter { $0.status == .done }.map(\.title)) : todayAllTitles.union(pendingTitles)
        var createdCount = 0

        guard let (ty, tm, td) = TimeZoneHelper.parseYMD(todayYMD) else { return 0 }

        performBatchMutations {
            for seed in birthdayProfile.ritualSeeds {
                if blockedTitles.contains(seed.title) { continue }

                let listID = lists.first(where: { $0.kind.fruit == seed.fruit })?.id
                let dueISO = TimeZoneHelper.formatISO(
                    TimeZoneHelper.instant(year: ty, month: tm, day: td, hour: seed.hour, minute: seed.minute, in: tz)
                )
                if let parent = createTask(draft: TaskDraft(
                    title: seed.title,
                    notes: seed.notes,
                    list_id: listID,
                    due_at: dueISO,
                    plan_at: dueISO,
                    priority: seed.fruit == .tanghulu ? 2 : 0,
                    duration_min: 30,
                    bucket: .active
                )) {
                    createdCount += 1
                    if !seed.subtasks.isEmpty {
                        for subTitle in seed.subtasks {
                            _ = createTask(draft: TaskDraft(
                                title: subTitle,
                                list_id: listID,
                                parent_id: parent.realTaskID
                            ))
                        }
                    }
                }
            }
        }

        if createdCount > 0 {
            triggerBirthdaySparkleBurst(normX: 0.48, normY: 0.52, colorHex: "#F3CF7A")
        }
        return createdCount
    }

    /// 一键收纳未完成的「生辰一日微仪式签」（合并为单张原子撤销票据，绝不挤爆 undoStack）
    @discardableResult
    public func archivePendingBirthdayRitualTasks() -> Int {
        let seedTitles = Set(birthdayProfile.ritualSeeds.map(\.title))
        let targets = (todayTasks + selectedDayTasks)
            .filter { $0.status == .pending && $0.parent_id == nil && seedTitles.contains($0.title) }
        var seen = Set<Int>()
        var deletedIDs: [Int] = []
        var onlineRefs: [TargetRef] = []
        let sharedStamp = TimeZoneHelper.formatISO(Date())
        let repo = activeRepo

        for item in targets where !seen.contains(item.realTaskID) {
            seen.insert(item.realTaskID)
            if (try? repo.softDeleteTask(id: item.realTaskID, sharedStamp: sharedStamp)) != nil {
                deletedIDs.append(item.realTaskID)
                if storageMode == .online && authSession != nil && !item.isSyntheticCompletionRow {
                    let ref = targetRef(for: item)
                    onlineRefs.append(ref)
                    try? repo.enqueueMutation(MutationItem(op: .taskDelete, target_id: ref))
                }
            }
        }

        if !deletedIDs.isEmpty {
            pushUndoTicket(UndoTicket(
                id: UUID().uuidString,
                message: "已收起 \(deletedIDs.count) 项生日小事",
                kind: .softDeleted(taskIDs: deletedIDs, deletedStamp: sharedStamp, onlineTargets: onlineRefs),
                createdAt: Date()
            ))
            if !onlineRefs.isEmpty {
                Task { await flushOutboxAndPull() }
            }
            reloadAllFromActiveRepo()
        }
        return deletedIDs.count
    }
}
