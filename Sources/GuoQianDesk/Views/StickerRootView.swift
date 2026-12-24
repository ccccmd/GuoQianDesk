import AppKit
import GuoQianDeskCore
import SwiftUI

/// 单卡四阶弹簧折笺主界面（精品单主舞台架构 · `71%+` 核心内容信噪比）：
/// - Stage 0 `edgeRibbon`：贴边 `26 × 192 pt` 宣纸竹签呼吸条（高斯距离核 Dock 波浪放大 + 定制宣纸右键快捷卡）；
/// - Stage 1 `compact`：紧凑日签贴纸 `368 × 384 pt`（手撕台历 + 今日竹签 + 专注常驻入口 + 周历/时间轴 + 待办流 + 零跳动悬浮速记）；
/// - Stage 2 `expanded`：展卷精品单舞台 `404 × 576 pt`（`今日` / `日程 [月历·时间轴·近期14天]` / `清单 [签板·四果工坊·收集箱·自建·暂缓]` + 多选整理条）；
/// - Stage 3 `focusPill`：迷你燃香灵动浮囊 `186 × 38 pt`（独立 1Hz 计时状态源，零主列表重绘）。
public struct StickerRootView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public var isMenuBarPopover: Bool = false
    @ObservedObject private var visibilityBox: SurfaceVisibilityBox
    public var onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)?
    public var onRequestDockEdge: (() -> Void)?
    public var onRequestClosePopover: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var primaryTabNS
    @Namespace private var rightLensNS
    @Namespace private var islandNS
    @Namespace private var basketChipNS
    @ViewState private var showSettings: Bool = false
    @ViewState private var settingsInitialTab: StorageSettingsSheet.SettingsTab = .appearance
    @ViewState private var showControlCenterPopover: Bool = false
    @ViewState private var isDynamicIslandPopoverOpen: Bool = false
    @ViewState private var showSealCabinet: Bool = false
    @ViewState private var showDayPoster: Bool = false
    @ViewState private var posterForceBirthdayStyle: Bool = false
    @ViewState private var showNewCustomListPopover: Bool = false
    @ViewState private var showManageCustomListsPopover: Bool = false
    @ViewState private var editingCustomList: TaskList? = nil
    @ViewState private var showCommemorativePopover: Bool = false
    @ViewState private var isCommemorativeCountdownHovered: Bool = false
    @ViewState private var isDateAnchorHovered: Bool = false
    @ViewState private var isCompletedHeaderHovered: Bool = false
    @ViewState private var compactDoneExpanded: Bool = false
    @ViewState private var expandedDoneCollapsed: Bool = false
    @ViewState private var hoveredPrimaryTab: PrimaryWorkspaceTab? = nil
    @ViewState private var highlightedTaskID: Int? = nil
    @ViewState private var dragSession = StickerDragSession()
    @ViewState private var cardSize: CGSize = CGSize(width: 368, height: 384)
    @ViewState private var ribbonHoverY: CGFloat? = nil

    // 多选批量整理态（严守 `AGENTS.md` `.batch-bar` 规范）
    @ViewState private var isBatchSelecting: Bool = false
    @ViewState private var batchSelectedIDs: Set<Int> = []
    @ViewState private var confirmBatchDelete: Bool = false
    @ViewState private var showBatchMovePopover: Bool = false
    @ViewState private var showBatchReschedulePopover: Bool = false
    @ViewState private var captureFocusToken: Int = 0
    @ViewState private var captureDismissToken: Int = 0
    @ViewState private var isCaptureDockActive: Bool = false
    public var forceExpandedCapturePreviewText: String? = nil

    public init(
        store: WorkspaceCoordinator,
        isMenuBarPopover: Bool = false,
        visibilityBox: SurfaceVisibilityBox? = nil,
        forceExpandedCapturePreviewText: String? = nil,
        onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)? = nil,
        onRequestDockEdge: (() -> Void)? = nil,
        onRequestClosePopover: (() -> Void)? = nil
    ) {
        self.store = store
        self.isMenuBarPopover = isMenuBarPopover
        self.visibilityBox = visibilityBox ?? SurfaceVisibilityBox(isSurfaceVisible: true, ownsGlobalSheets: true)
        self.forceExpandedCapturePreviewText = forceExpandedCapturePreviewText
        self.onRequestStageResize = onRequestStageResize
        self.onRequestDockEdge = onRequestDockEdge
        self.onRequestClosePopover = onRequestClosePopover
    }

    private var palette: OrchardPalette {
        OrchardPalette.resolve(store.themeStyle)
    }

    private var effectiveStage: WorkspaceCoordinator.CardStage {
        if isMenuBarPopover {
            let st = store.popoverStage
            return (st == .edgeRibbon || st == .focusPill) ? .compact : st
        }
        return store.desktopStage
    }

    private var canAnimateAtmosphere: Bool {
        visibilityBox.canRunContinuousAnimation && store.ambientVisualIntensity == .full
    }

    private var shouldShowBirthdayFeatures: Bool {
        store.editionManifest.isGiftEdition
    }

    private var headerCommemorativeLabel: String? {
        if shouldShowBirthdayFeatures {
            let days = store.birthdayProfile.daysUntilNextBirthday(from: store.todayYMD)
            if days == 0 {
                return "\(store.birthdayProfile.recipientName)生日快乐"
            } else if days <= 30 {
                return "\(store.birthdayProfile.recipientName)生日 · \(days)天后"
            } else {
                return "\(store.birthdayProfile.formattedBirthdayLabel) · \(store.birthdayProfile.recipientName)生日"
            }
        }
        if let topCD = store.pinnedCountdowns.first {
            let delta = topCD.daysDelta(from: store.todayYMD)
            if delta == 0 {
                return "\(topCD.title) · 今天"
            } else if delta > 0 {
                return "\(topCD.title) · \(delta)天后"
            } else {
                return "\(topCD.title) · 已\(-delta)天"
            }
        }
        return nil
    }

    private var activeCreateDefaultListID: Int? {
        switch store.basketFilter {
        case .fruit(let fk) where fk != .lemon:
            return store.lists.first(where: { $0.kind.fruit == fk })?.id
        case .customList(let lid):
            return lid
        default:
            return nil
        }
    }

    private func ensureExpandedForTallModal() {
        if effectiveStage != .expanded {
            switchStage(to: .expanded)
        }
    }

    /// 解决小窗(368×384)弹出 388pt Sheet 时的「窗口缩放 + 子 Sheet 下拉」同帧互搏：
    /// 若当前处于紧凑小窗，先完成 120Hz 窗口展卷形变，落定后再丝滑拉出模态面板；若已在大窗则 0ms 即刻打开。
    private func presentAfterExpandIfNeeded(_ action: @escaping () -> Void) {
        if effectiveStage != .expanded {
            switchStage(to: .expanded)
            let delay: TimeInterval = reduceMotion ? 0.01 : 0.21
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                action()
            }
        } else {
            action()
        }
    }

    private func exitBatchSelection() {
        isBatchSelecting = false
        batchSelectedIDs.removeAll()
        confirmBatchDelete = false
        showBatchMovePopover = false
        showBatchReschedulePopover = false
    }

    public var body: some View {
        attachSmartSheets(to: stageSwitchContent)
            .environment(\.colorScheme, palette.isDark ? .dark : .light)
            .onReceive(NotificationCenter.default.publisher(for: .gqPresentSurfaceSheet)) { note in
                guard visibilityBox.ownsGlobalSheets,
                      let raw = note.object as? String,
                      let req = SurfaceSheetRequest(rawValue: raw) else { return }
                switch req {
                case .settings:
                    openSettingsStudio(tab: .appearance)
                case .settingsAI:
                    openSettingsStudio(tab: .intelligence)
                case .sealCabinet:
                    presentAfterExpandIfNeeded { showSealCabinet = true }
                case .dayPoster:
                    presentAfterExpandIfNeeded {
                        posterForceBirthdayStyle = false
                        showDayPoster = true
                    }
                }
            }
            .onChange(of: store.isAiComposerOpen) { _, open in if open { ensureExpandedForTallModal() } }
            .onChange(of: store.isCountdownCabinetOpen) { _, open in if open { ensureExpandedForTallModal() } }
            .onChange(of: store.isDailyPlanSheetOpen) { _, open in if open { ensureExpandedForTallModal() } }
            .onChange(of: store.isDailyReviewSheetOpen) { _, open in if open { ensureExpandedForTallModal() } }
            .onChange(of: store.isTrashSheetOpen) { _, open in if open { ensureExpandedForTallModal() } }
            .onChange(of: store.primaryTab) { _, _ in exitBatchSelection() }
            .onChange(of: store.basketFilter) { _, _ in exitBatchSelection() }
            .onChange(of: store.selectedDayYMD) { _, _ in exitBatchSelection() }
    }

    @ViewBuilder
    private var stageSwitchContent: some View {
        let anchorAlign: Alignment = (store.dockedEdgeRaw == "left") ? .topLeading : .topTrailing
        let anchorUnit: UnitPoint = (store.dockedEdgeRaw == "left") ? .topLeading : .topTrailing

        ZStack(alignment: anchorAlign) {
            switch effectiveStage {
            case .edgeRibbon:
                edgeBreathingRibbonBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: anchorAlign)
                    .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: anchorUnit)))
            case .focusPill:
                FocusIncensePillStageView(
                    focusSession: store.focusSession,
                    durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                    boundTaskTitle: store.focusBoundTaskTitle,
                    palette: palette,
                    themeStyle: store.themeStyle,
                    paperOpacity: store.paperOpacity,
                    onExpandBack: {
                        let target: WorkspaceCoordinator.CardStage = (store.stageBeforeFocusPill == .expanded) ? .expanded : .compact
                        onRequestStageResize?(target)
                        withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
                            store.exitFocusPill()
                        }
                    },
                    onStopFocus: {
                        let target: WorkspaceCoordinator.CardStage = (store.stageBeforeFocusPill == .expanded) ? .expanded : .compact
                        onRequestStageResize?(target)
                        withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
                            store.toggleFocusZipper(locked: false)
                        }
                    },
                    onHideDesktop: {
                        store.hideDesktopSticker()
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.opacity.combined(with: .scale(scale: 0.88, anchor: .top)))
            case .compact, .expanded:
                mainCardBody
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: anchorUnit)))
            }
        }
        .sheet(isPresented: $showSettings) {
            StorageSettingsSheet(
                store: store,
                palette: palette,
                initialTab: settingsInitialTab,
                onOpenBirthdayPoster: shouldShowBirthdayFeatures ? {
                    ensureExpandedForTallModal()
                    posterForceBirthdayStyle = true
                    showDayPoster = true
                } : nil
            ) {
                showSettings = false
            }
            .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
            .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
        }
        .sheet(isPresented: $showSealCabinet) {
            SeasonalSealCabinetView(
                seals: store.seasonalSeals,
                currentTermName: store.almanac?.currentTerm,
                palette: palette
            ) {
                showSealCabinet = false
            }
            .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
            .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
        }
        .sheet(isPresented: $showDayPoster) {
            DaySummaryPosterSheetView(
                dayYMD: store.selectedDayYMD,
                almanac: SolarAlmanac.compute(for: store.selectedDayYMD),
                tasks: store.selectedDayTasks,
                unlockedSealCount: store.unlockedSealCount,
                reflectionText: store.selectedDayReview?.reflection_text,
                birthdayProfile: shouldShowBirthdayFeatures ? store.birthdayProfile : nil,
                forceBirthdayStyle: posterForceBirthdayStyle,
                palette: palette,
                onOpenEveningReview: {
                    ensureExpandedForTallModal()
                    store.isDailyReviewSheetOpen = true
                }
            ) {
                showDayPoster = false
                posterForceBirthdayStyle = false
            }
            .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
            .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
        }
    }

    @ViewBuilder
    private func attachSmartSheets<Content: View>(to content: Content) -> some View {
        if visibilityBox.ownsGlobalSheets {
            content
                .sheet(isPresented: $store.isAiComposerOpen) {
                    AiDraftComposerSheetView(store: store, palette: palette) {
                        store.isAiComposerOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
                .sheet(isPresented: $store.isCountdownCabinetOpen) {
                    CountdownCabinetSheetView(store: store, palette: palette) {
                        store.isCountdownCabinetOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
                .sheet(isPresented: $store.isDailyPlanSheetOpen) {
                    DailySmartPlanSheetView(store: store, palette: palette) {
                        store.isDailyPlanSheetOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
                .sheet(isPresented: $store.isDailyReviewSheetOpen) {
                    EveningReviewSheetView(
                        store: store,
                        palette: palette,
                        onOpenPoster: {
                            ensureExpandedForTallModal()
                            showDayPoster = true
                        }
                    ) {
                        store.isDailyReviewSheetOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
                .sheet(isPresented: $store.isTrashSheetOpen) {
                    TrashCabinetSheetView(store: store, palette: palette) {
                        store.isTrashSheetOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
        } else {
            content
        }
    }

    // MARK: - Stage 0: 屏幕边缘 26pt 宣纸竹签呼吸条（全定制右键快捷卡）

    public static func gaussianDockFruitSize(hoverY: CGFloat?, slotCenterY: CGFloat) -> CGFloat {
        guard let hy = hoverY else { return 14.0 }
        let d = Double(hy - slotCenterY)
        let weight = Foundation.exp(-(d * d) / 420.0)
        return 14.0 + CGFloat(12.0 * weight)
    }

    private var edgeBreathingRibbonBody: some View {
        let pendingCount = store.todayTasks.filter { $0.status == .pending }.count
        let fruits = FruitKind.allCases

        return ZStack {
            XuanGlassCardSurface(
                palette: palette,
                themeStyle: store.themeStyle,
                paperOpacity: store.paperOpacity,
                cornerRadius: 13,
                trackHoverRim: false,
                visualIntensity: .subtle,
                isSurfaceVisible: false
            )

            VStack(spacing: 6) {
                Circle()
                    .fill(store.isFocusLocked ? palette.statusJade : palette.inkSoft.opacity(0.65))
                    .frame(width: 5.5, height: 5.5)

                ForEach(Array(fruits.enumerated()), id: \.element.id) { idx, fk in
                    let approxSlotY: CGFloat = 34 + CGFloat(idx) * 25
                    let magSize = reduceMotion ? 13.0 : min(20.0, Self.gaussianDockFruitSize(hoverY: ribbonHoverY, slotCenterY: approxSlotY))
                    Button {
                        HapticsEngine.snap()
                        store.primaryTab = .lists
                        store.basketFilter = .fruit(fk)
                        switchStage(to: .expanded)
                    } label: {
                        FruitEmblemCanvas(kind: fk, size: magSize, mode: .flat, solo: true, tiny: true, palette: palette)
                            .frame(width: 24, height: 23)
                    }
                    .buttonStyle(.plain)
                    .help("查看「\(fk.roleTag)」清单（待办 \(store.selectedDayPendingByFruit[fk] ?? 0) 项）")
                }

                Rectangle()
                    .fill(palette.line)
                    .frame(width: 12, height: 1)
                    .padding(.vertical, 4)

                Text("\(pendingCount)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.ink)
            }
            .padding(.vertical, 10)
        }
        .frame(width: 26, height: 192)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.72)) {
                    ribbonHoverY = pt.y
                }
            case .ended:
                withAnimation(.spring(response: 0.28, dampingFraction: 0.70)) {
                    ribbonHoverY = nil
                }
            }
        }
        .onTapGesture {
            HapticsEngine.snap()
            switchStage(to: .compact)
        }
        .orchardContextPopover(palette: palette) { dismiss in
            VStack(alignment: .leading, spacing: 3) {
                Text("果签贴边栏")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                OrchardHairline(palette: palette, opacity: 0.72)
                OrchardMenuRow("展开为简洁视图", systemImage: "rectangle.portrait", palette: palette) {
                    dismiss()
                    switchStage(to: .compact)
                }
                OrchardMenuRow("展开为完整视图", systemImage: "arrow.up.left.and.arrow.down.right", palette: palette) {
                    dismiss()
                    switchStage(to: .expanded)
                }
                OrchardHairline(palette: palette, opacity: 0.72)
                OrchardMenuRow("隐藏到顶部菜单栏", systemImage: "eye.slash", palette: palette) {
                    dismiss()
                    store.hideDesktopSticker()
                }
            }
            .padding(7)
            .frame(width: 176)
        }
        .help("果签贴边栏 · 点击某颗果子直达对应清单，点击空白处展开")
    }

    // MARK: - Stage 1 & Stage 2: 紧凑贴纸 (`368×384`) ↔ 精品单主舞台展卷笺 (`404×576`)

    private var mainCardBody: some View {
        let isExpanded = (effectiveStage == .expanded)

        return ScrollViewReader { scrollProxy in
            ZStack {
                XuanGlassCardSurface(
                    palette: palette,
                    themeStyle: store.themeStyle,
                    paperOpacity: store.paperOpacity,
                    cornerRadius: OrchardRadius.l,
                    trackHoverRim: false,
                    visualIntensity: store.ambientVisualIntensity,
                    particleKind: store.currentAtmosphericParticle,
                    timeZone: store.activeTimeZone,
                    isSurfaceVisible: visibilityBox.canRunContinuousAnimation
                )

                VStack(spacing: isExpanded ? 7.5 : 6.5) {
                    // 1. 恒定存活三段式精工顶栏（左微台历与节气题款 · 中灵动岛胶囊 · 右工具簇，大小屏切换 0 销毁）
                    headerToolbar(isExpanded: isExpanded)

                    // 1a. 置顶倒数日轻量单行条
                    if !store.pinnedCountdowns.isEmpty && !shouldShowBirthdayFeatures {
                        CountdownPinnedRibbonView(
                            pinnedItems: store.pinnedCountdowns,
                            todayYMD: store.todayYMD,
                            palette: palette
                        ) {
                            presentAfterExpandIfNeeded {
                                store.isCountdownCabinetOpen = true
                            }
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // 1b. 准点提醒内联条
                    if let dueAlert = store.activeReminderAlerts.first {
                        inlineReminderAlertBar(dueAlert)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // 2. 零挤压一级导航卷轴抽屉（内部锁最小净宽 378pt，高度 0 <-> 28pt 平滑卷展，彻底消灭 368pt 过渡期水平挤压）
                    expandedPrimaryNavDrawer(isExpanded: isExpanded)

                    // 3. 同源持久化核心主舞台（今日周历 + 任务列表 ScrollView 在 compact <-> expanded 切换时 100% 存活、0 丢滚动偏移！）
                    unifiedPrimaryStage(isExpanded: isExpanded, scrollProxy: scrollProxy)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // 4. 恒定存活底部零遮挡内联双态新建待办坞（大小屏切换不丢焦点与输入草稿）
                    QuickCaptureBarView(
                        lists: store.lists,
                        tags: store.tags,
                        todayYMD: store.selectedDayYMD,
                        actualTodayYMD: store.todayYMD,
                        defaultCreateListID: activeCreateDefaultListID,
                        defaultSomedayBucket: (store.primaryTab == .lists && store.basketFilter == .someday),
                        timeZone: store.activeTimeZone,
                        palette: palette,
                        focusRequestToken: captureFocusToken,
                        dismissFocusToken: captureDismissToken,
                        forceExpandedPreviewText: forceExpandedCapturePreviewText,
                        onFocusStateChanged: { active in
                            isCaptureDockActive = active
                            if active {
                                if isBatchSelecting {
                                    exitBatchSelection()
                                }
                                if isDynamicIslandPopoverOpen || store.isIncenseCurtainOpen {
                                    withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                        isDynamicIslandPopoverOpen = false
                                        store.isIncenseCurtainOpen = false
                                    }
                                }
                            }
                        },
                        onOpenPalette: {
                            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                store.isCommandPaletteOpen = true
                            }
                        },
                        onOpenAiComposer: { seed in
                            presentAfterExpandIfNeeded {
                                store.aiComposerSeedText = seed
                                store.isAiComposerOpen = true
                            }
                        },
                        onCreateDetailedTask: { sub in
                            withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                if let created = store.createDetailedTask(
                                    title: sub.title,
                                    notes: sub.notes,
                                    priority: sub.priority,
                                    listID: sub.listID,
                                    bucket: (store.primaryTab == .lists && store.basketFilter == .someday) ? .someday : .active,
                                    hasDate: sub.hasDate,
                                    dateYMD: sub.dateYMD,
                                    dueDateYMD: sub.dueDateYMD,
                                    hasTime: sub.hasTime,
                                    hour: sub.hour,
                                    minute: sub.minute,
                                    hasReminder: sub.hasReminder,
                                    recurChoice: sub.recurChoice ?? "none",
                                    tagNames: sub.tagNames ?? [],
                                    subtaskTitles: sub.subtaskTitles
                                ) {
                                    scrollToNewlyCreatedTask(created, scrollProxy: scrollProxy)
                                }
                            }
                        },
                        onSubmitStructured: { raw, overrides in
                            let created = withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                store.quickAdd(rawInput: raw, overrides: overrides)
                            }
                            if let created = created {
                                scrollToNewlyCreatedTask(created, scrollProxy: scrollProxy)
                            }
                        },
                        onSubmitText: { raw in
                            let created = withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                store.quickAdd(rawInput: raw)
                            }
                            if let created = created {
                                scrollToNewlyCreatedTask(created, scrollProxy: scrollProxy)
                            }
                        }
                    )
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                // 从 26×192 或 186×38 展开时锁定最小内部画布 368×340，随窗口平滑显露而不夹扁文字
                .frame(minWidth: 368, minHeight: 340)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                // 前景交互层：飞果抛物线、拖拽幽灵卡、同源灵动岛悬浮卡、沉浸焚香专注幕、满串归档礼与命令面板
                if let flight = store.activeFlight, store.ambientVisualIntensity == .full {
                    FlyingFruitArcOverlay(event: flight, palette: palette)
                        .zIndex(50)
                }

                PendulumDraggingTaskOverlay(dragSession: dragSession, palette: palette)

                if isDynamicIslandPopoverOpen {
                    ZStack(alignment: .top) {
                        Color.black.opacity(palette.isDark ? 0.36 : 0.08)
                            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                            .onTapGesture {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    isDynamicIslandPopoverOpen = false
                                }
                            }

                        DynamicIslandPopoverCardView(
                            todayTasks: store.todayTasks,
                            overdueCount: store.overdueTriageQueue.count,
                            focusSession: store.focusSession,
                            isFocusLocked: store.isFocusLocked,
                            focusDurationMinutes: store.focusDurationMinutes,
                            activeFocusMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                            boundTaskTitle: store.focusBoundTaskTitle,
                            boundTaskID: store.focusBoundTaskID,
                            timeZone: store.activeTimeZone,
                            islandNamespace: islandNS,
                            palette: palette,
                            onSelectCategory: { fk in
                                if !isExpanded {
                                    switchStage(to: .expanded)
                                }
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.primaryTab = .lists
                                    store.basketFilter = .fruit(fk)
                                    store.isFruitAtelierActive = (fk == .lemon && !store.overdueTriageQueue.isEmpty)
                                }
                            },
                            onStartFocus: { suggested in
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.toggleFocusZipper(
                                        locked: true,
                                        taskTitle: suggested?.title,
                                        taskID: suggested?.realTaskID
                                    )
                                }
                            },
                            onStopFocus: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.toggleFocusZipper(locked: false)
                                    store.isIncenseCurtainOpen = false
                                }
                            },
                            onChangeFocusMinutes: { mins in
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.focusDurationMinutes = mins
                                }
                            },
                            onCompleteBoundTask: { bound in
                                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                    store.toggleComplete(bound)
                                    store.toggleFocusZipper(locked: false)
                                    store.isIncenseCurtainOpen = false
                                }
                            },
                            onShrinkToMiniPill: isMenuBarPopover ? nil : {
                                onRequestStageResize?(.focusPill)
                                withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
                                    isDynamicIslandPopoverOpen = false
                                    store.isIncenseCurtainOpen = false
                                    store.enterFocusPill()
                                }
                            },
                            onOpenIncenseCurtain: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    isDynamicIslandPopoverOpen = false
                                    store.isIncenseCurtainOpen = true
                                }
                            },
                            onOpenDailySummary: {
                                presentAfterExpandIfNeeded {
                                    store.isDailyReviewSheetOpen = true
                                }
                            },
                            onClose: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    isDynamicIslandPopoverOpen = false
                                }
                            }
                        )
                        .padding(.top, 42)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .top)).combined(with: .offset(y: -4)))
                    .zIndex(52)
                }

                if store.isIncenseCurtainOpen {
                    IncenseZenCurtainView(
                        focusSession: store.focusSession,
                        durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                        boundTaskTitle: store.focusBoundTaskTitle,
                        palette: palette,
                        allowContinuousAnimation: visibilityBox.canRunContinuousAnimation,
                        onCollapseCurtain: {
                            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                store.isIncenseCurtainOpen = false
                            }
                        },
                        onShrinkToPill: {
                            if isMenuBarPopover {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.isIncenseCurtainOpen = false
                                }
                            } else {
                                onRequestStageResize?(.focusPill)
                                withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
                                    store.isIncenseCurtainOpen = false
                                    store.enterFocusPill()
                                }
                            }
                        },
                        onUnlockStop: {
                            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                store.toggleFocusZipper(locked: false)
                                store.isIncenseCurtainOpen = false
                            }
                        }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(58)
                }

                if let sealedTitle = store.activeSealCeremonyTitle {
                    TanghuluSealCeremonyOverlay(
                        projectTitle: sealedTitle,
                        palette: palette
                    ) {
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            store.dismissSealCeremony()
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    .zIndex(65)
                }

                if store.isOverdueTriageOpen && !store.overdueTriageQueue.isEmpty {
                    ZStack {
                        Color.black.opacity(palette.isDark ? 0.46 : 0.18)
                            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    store.isOverdueTriageOpen = false
                                }
                            }

                        OverdueTriageDeckView(
                            queue: store.overdueTriageQueue,
                            todayYMD: store.todayYMD,
                            timeZone: store.activeTimeZone,
                            palette: palette,
                            isCompactStage: !isExpanded,
                            onDecide: { task, decision in
                                store.applyTriageDecision(task, decision: decision)
                            },
                            onClose: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    store.isOverdueTriageOpen = false
                                }
                            }
                        )
                        .padding(.horizontal, 12)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    .zIndex(55)
                }

                if store.isCommandPaletteOpen {
                    ZStack(alignment: .top) {
                        Color.black.opacity(palette.isDark ? 0.45 : 0.18)
                            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                            .onTapGesture {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    store.isCommandPaletteOpen = false
                                }
                            }

                        CommandPaletteOverlayView(
                            store: store,
                            palette: palette,
                            onOpenSealCabinet: {
                                ensureExpandedForTallModal()
                                showSealCabinet = true
                            },
                            onOpenDayPoster: {
                                ensureExpandedForTallModal()
                                showDayPoster = true
                            },
                            onOpenSettings: {
                                openSettingsStudio()
                            },
                            onSelectTask: { tapped in
                                focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                            },
                            onClose: {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    store.isCommandPaletteOpen = false
                                }
                            }
                        )
                        .padding(10)
                        .padding(.top, 18)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                    .zIndex(60)
                }

                CircularThemeRevealOverlay(
                    reveal: store.activeThemeReveal,
                    currentPalette: palette,
                    cornerRadius: OrchardRadius.l
                )

                if store.isBirthdayCeremonyPresented && isExpanded {
                    BirthdayCeremonyOverlayView(
                        profile: store.birthdayProfile,
                        palette: palette,
                        onInteractiveHoverChanged: { h in
                            visibilityBox.updateInteractiveHover(h)
                        },
                        onOpenBirthdayPoster: {
                            ensureExpandedForTallModal()
                            posterForceBirthdayStyle = true
                            showDayPoster = true
                        },
                        onFinish: {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                                store.dismissBirthdayOpeningCeremony(markUnsealed: true)
                            }
                        }
                    )
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    .zIndex(75)
                }
            }
            .coordinateSpace(name: "StickerCardSpace")
            .onAppear {
                if store.isBirthdayCeremonyPresented && effectiveStage != .expanded {
                    switchStage(to: .expanded)
                }
            }
            .onChange(of: store.isBirthdayCeremonyPresented) { _, presented in
                if presented && effectiveStage != .expanded {
                    switchStage(to: .expanded)
                }
            }
            .onChange(of: store.highlightedTaskID) { _, nextID in
                guard let targetID = nextID else { return }
                highlightedTaskID = targetID
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    scrollProxy.scrollTo(targetID, anchor: .center)
                }
            }
            .background(
                GeometryReader { rootGeo in
                    Color.clear
                        .onAppear { cardSize = rootGeo.size }
                        .onChange(of: rootGeo.size) { _, next in
                            if !visibilityBox.isAnimatingWindowMorph {
                                cardSize = next
                            }
                        }
                        .onChange(of: visibilityBox.isAnimatingWindowMorph) { _, morphing in
                            if !morphing {
                                cardSize = FloatingStickerPanel.size(for: effectiveStage)
                            }
                        }
                }
            )
            .background(keyboardShortcutsLayer(isExpanded: isExpanded))
            .clipped()
        }
    }

    // MARK: - 展卷态一级导航带（`今日 | 日程 | 清单` + 当前视角专属右侧透镜）

    @ViewBuilder
    private func expandedPrimaryNavDrawer(isExpanded: Bool) -> some View {
        expandedPrimaryNavRow
            .frame(minWidth: 378, maxWidth: .infinity, alignment: .leading)
            .frame(height: isExpanded ? 27 : 0, alignment: .top)
            .opacity(isExpanded ? 1.0 : 0.0)
            .scaleEffect(y: isExpanded ? 1.0 : 0.94, anchor: .top)
            .clipped()
            .allowsHitTesting(isExpanded)
            .accessibilityHidden(!isExpanded)
    }

    private var expandedPrimaryNavRow: some View {
        HStack(spacing: 4) {
            HStack(spacing: 1.5) {
                ForEach(PrimaryWorkspaceTab.allCases) { tab in
                    let active = (store.primaryTab == tab)
                    let hovered = (hoveredPrimaryTab == tab)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                            store.primaryTab = tab
                            if tab == .today && store.basketFilter != .all {
                                store.basketFilter = .all
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundStyle(active ? palette.brand : (hovered ? palette.ink : palette.inkSoft))
                            Text(tab.label)
                                .font(.system(size: 10.2, weight: active ? .semibold : .medium))
                                .foregroundStyle(active ? palette.ink : (hovered ? palette.ink : palette.inkSoft))
                            if tab == .today && store.selectedDayTotalPendingCount > 0 {
                                Text("\(store.selectedDayTotalPendingCount)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(active ? palette.brandDeep : palette.inkSoft)
                                    .padding(.horizontal, 3.8)
                                    .padding(.vertical, 0.5)
                                    .background(active ? palette.brandSoft : Color.clear, in: Capsule(style: .circular))
                            } else if tab == .lists && !store.overdueTriageQueue.isEmpty {
                                Circle()
                                    .fill(palette.fruitFill(.lemon))
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .fill(palette.cardRaised)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                            .strokeBorder(palette.lineStrong, lineWidth: 0.9)
                                    )
                                    .shadow(color: palette.raisedShadowColor, radius: 1.8, y: 0.8)
                                    .matchedGeometryEffect(id: "primary_stage_pill", in: primaryTabNS)
                            } else if hovered {
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .fill(palette.card.opacity(0.6))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .onHover { h in hoveredPrimaryTab = h ? tab : (hoveredPrimaryTab == tab ? nil : hoveredPrimaryTab) }
                }
            }
            .padding(2)
            .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 9.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 0.85)
            )

            Spacer(minLength: 2)

            switch store.primaryTab {
            case .today:
                if store.taskListDisplayMode == .stream {
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.84)) {
                            if isBatchSelecting {
                                exitBatchSelection()
                            } else {
                                isBatchSelecting = true
                            }
                        }
                    } label: {
                        Image(systemName: "checklist")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isBatchSelecting ? palette.brand : palette.inkSoft)
                    }
                    .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: isBatchSelecting, size: 22))
                    .help(isBatchSelecting ? "退出多选批量整理" : "多选批量整理（完成 / 移清单 / 改期 / 删除）")

                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                            store.isTodayWeekStripCollapsed.toggle()
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: store.isTodayWeekStripCollapsed ? "calendar" : "chevron.up")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("周历")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 3)
                        .background(palette.card.opacity(0.86), in: Capsule(style: .circular))
                        .overlay(Capsule(style: .circular).strokeBorder(palette.line, lineWidth: 0.85))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .help(store.isTodayWeekStripCollapsed ? "展开 7 日周历条" : "收起周历条，获得更大待办视口")
                }

                HStack(spacing: 1.5) {
                    ForEach(WorkspaceCoordinator.TaskListDisplayMode.allCases, id: \.rawValue) { mode in
                        let active = (store.taskListDisplayMode == mode)
                        Button {
                            HapticsEngine.tick()
                            exitBatchSelection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                store.taskListDisplayMode = mode
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: mode == .quadrantMatrix ? "square.grid.2x2" : "list.bullet")
                                    .font(.system(size: 8.8, weight: .semibold))
                                Text(mode.label)
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium))
                            }
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(active ? palette.ink : palette.inkSoft)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 3)
                            .background {
                                if active {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(palette.cardRaised)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(palette.lineStrong, lineWidth: 0.9)
                                        )
                                        .shadow(color: Color.black.opacity(palette.isDark ? 0.24 : 0.05), radius: 1.5, y: 0.8)
                                        .matchedGeometryEffect(id: "right_lens_today", in: rightLensNS)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 9.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: 0.85)
                )

            case .schedule:
                HStack(spacing: 2) {
                    ForEach(ScheduleLens.allCases) { lens in
                        let active = (store.scheduleLens == lens)
                        Button {
                            HapticsEngine.tick()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                store.scheduleLens = lens
                            }
                        } label: {
                            Text(lens.label)
                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(active ? palette.ink : palette.inkSoft)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background {
                                    if active {
                                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                            .fill(palette.cardRaised)
                                            .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(palette.lineStrong, lineWidth: 0.9))
                                            .shadow(color: palette.raisedShadowColor, radius: 1.5, y: 0.8)
                                            .matchedGeometryEffect(id: "right_lens_sched", in: rightLensNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 9.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: 0.85)
                )

            case .lists:
                if case .fruit(let activeFruit) = store.basketFilter {
                    HStack(spacing: 2) {
                        let listOn = !store.isFruitAtelierActive
                        Button("列表") {
                            HapticsEngine.tick()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                                store.isFruitAtelierActive = false
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: listOn ? .bold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(listOn ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background {
                            if listOn {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.cardRaised)
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.lineStrong, lineWidth: 0.9))
                                    .matchedGeometryEffect(id: "right_lens_fruit", in: rightLensNS)
                            }
                        }

                        Button(FourFruitAtelierContainerView.atelierBadgeTitle(for: activeFruit)) {
                            HapticsEngine.tick()
                            exitBatchSelection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                                store.isFruitAtelierActive = true
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: !listOn ? .bold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(!listOn ? palette.fruitCat(activeFruit) : palette.inkSoft)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background {
                            if !listOn {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(palette.fruitTone(activeFruit))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.fruitCat(activeFruit).opacity(0.65), lineWidth: 0.9))
                                    .matchedGeometryEffect(id: "right_lens_fruit", in: rightLensNS)
                            }
                        }
                    }
                    .padding(2)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.line, lineWidth: 0.85))
                } else {
                    HStack(spacing: 4) {
                        Button {
                            HapticsEngine.tick()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.84)) {
                                if isBatchSelecting {
                                    exitBatchSelection()
                                } else {
                                    isBatchSelecting = true
                                }
                            }
                        } label: {
                            Image(systemName: "checklist")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(isBatchSelecting ? palette.brand : palette.inkSoft)
                        }
                        .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: isBatchSelecting, size: 22))
                        .help(isBatchSelecting ? "退出多选批量整理" : "多选批量整理")

                        if !store.lists.filter({ $0.kind == .custom }).isEmpty {
                            Button {
                                HapticsEngine.tick()
                                showManageCustomListsPopover = true
                            } label: {
                                HStack(spacing: 2) {
                                    Image(systemName: "list.bullet.rectangle")
                                        .font(.system(size: 9))
                                    Text("管理")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(palette.inkSoft)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3.5)
                                .background(palette.card.opacity(0.86), in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .popover(isPresented: $showManageCustomListsPopover, arrowEdge: .bottom) {
                                CustomListManagerPopoverView(
                                    customLists: store.lists.filter { $0.kind == .custom },
                                    palette: palette,
                                    onSelectEdit: { target in
                                        showManageCustomListsPopover = false
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                            editingCustomList = target
                                        }
                                    },
                                    onReorder: { orderedIDs in
                                        store.reorderUserCustomLists(orderedIDs: orderedIDs)
                                    },
                                    onCreateNew: {
                                        showManageCustomListsPopover = false
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                            showNewCustomListPopover = true
                                        }
                                    },
                                    onClose: {
                                        showManageCustomListsPopover = false
                                    }
                                )
                            }
                        }

                        Button {
                            HapticsEngine.tick()
                            showNewCustomListPopover = true
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "plus")
                                    .font(.system(size: 9, weight: .bold))
                                Text("新建清单")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(palette.brandSoft, in: Capsule())
                            .overlay(Capsule().strokeBorder(palette.brand.opacity(0.38), lineWidth: 0.85))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .popover(isPresented: $showNewCustomListPopover, arrowEdge: .bottom) {
                            CustomListEditorPopoverView(
                                existingList: nil,
                                palette: palette,
                                onSave: { name, color in
                                    if let created = store.createUserCustomList(name: name, color: color) {
                                        store.basketFilter = .customList(created.id)
                                    }
                                    showNewCustomListPopover = false
                                },
                                onCancel: {
                                    showNewCustomListPopover = false
                                }
                            )
                        }
                    }
                    .popover(item: $editingCustomList, arrowEdge: .bottom) { targetList in
                        CustomListEditorPopoverView(
                            existingList: targetList,
                            palette: palette,
                            onSave: { nextName, nextColor in
                                store.updateUserCustomList(id: targetList.id, name: nextName, color: nextColor)
                                editingCustomList = nil
                            },
                            onDelete: {
                                store.deleteUserCustomList(id: targetList.id)
                                editingCustomList = nil
                            },
                            onCancel: {
                                editingCustomList = nil
                            }
                        )
                    }
                }
            }
        }
    }

    // MARK: - 同源持久化主舞台（`compact` 与 `expanded` 共用同一棵 `MiniWeekRibbonView + taskListScrollArea` 树，0 销毁、0 丢滚动偏移！）

    @ViewBuilder
    private func unifiedPrimaryStage(isExpanded: Bool, scrollProxy: ScrollViewProxy) -> some View {
        let activeTab: PrimaryWorkspaceTab = isExpanded ? store.primaryTab : .today

        switch activeTab {
        case .today:
            if isExpanded && store.taskListDisplayMode == .quadrantMatrix {
                EisenhowerMatrixView(
                    tasks: store.selectedDayTasks,
                    subtasksByParent: store.subtasksByParent,
                    lists: store.lists,
                    availableTags: store.tags,
                    todayYMD: store.todayYMD,
                    timeZone: store.activeTimeZone,
                    palette: palette,
                    cardSize: cardSize,
                    dragSession: dragSession,
                    onEndDragSession: {
                        dragSession.endDrag(coordinator: store, cardSize: cardSize)
                    },
                    onToggleComplete: { item, sx, sy in
                        store.toggleComplete(item, sourceNormX: sx, sourceNormY: sy)
                    },
                    onMoveToQuadrant: { item, q in
                        _ = store.moveTaskToQuadrant(item, quadrant: q)
                    },
                    onPinAsCountdown: { item, nextTitle, nextNotes, nextListID in
                        let target = TimeZoneHelper.ymd(of: item.due_at ?? item.plan_at, in: store.activeTimeZone) ?? store.selectedDayYMD
                        let fk = store.lists.first(where: { $0.id == nextListID })?.kind.fruit ?? item.fruitKind ?? .tanghulu
                        _ = store.saveCountdown(
                            title: nextTitle,
                            targetYMD: target,
                            recurrence: .none,
                            fruitKind: fk,
                            isPinned: true,
                            notes: nextNotes
                        )
                    },
                    onFocusTask: { item in
                        store.toggleFocusZipper(locked: true, taskTitle: item.title, taskID: item.realTaskID)
                    },
                    onRescheduleTask: { item, offset in
                        store.rescheduleTask(item, dayOffsetFromToday: offset)
                    },
                    onSaveEditTask: { item, nextTitle, nextNotes, nextPrio, nextListID in
                        store.updateTask(item, title: nextTitle, notes: nextNotes, listID: .some(nextListID), priority: nextPrio)
                    },
                    onEraseDeleteTask: { item in
                        store.deleteTaskWithEraser(item)
                    },
                    chainMembersProvider: { item in
                        store.chainMembers(for: item)
                    },
                    onAiDecompose: { item, nextTitle, nextNotes in
                        let onlineSess: AuthSession? = (store.storageMode == .online) ? store.authSession : nil
                        let remoteTaskID: Int? = (store.storageMode == .online && item.realTaskID > 0) ? item.realTaskID : nil
                        let res = await store.aiClient.decomposeTaskGoal(
                            taskID: remoteTaskID,
                            title: nextTitle,
                            notes: nextNotes,
                            onlineSession: onlineSess,
                            directConfig: store.aiConfig,
                            directApiKey: store.loadSavedAiApiKey()
                        )
                        return res.steps
                    },
                    onCommitDecomposedSteps: { item, steps in
                        _ = store.commitDecomposedSubtasks(for: item, steps: steps)
                    },
                    onAppendChainContinuation: { item, contTitle in
                        _ = store.appendContinuationTask(after: item, title: contTitle)
                    },
                    onUnlinkChain: { item in
                        store.unlinkTaskFromChain(item)
                    },
                    onApplyServePreset: { item, preset in
                        store.applyTennisServePreset(item, preset: preset)
                    },
                    onSaveDetailedTask: { item, sub in
                        store.applyDetailedTaskEdit(
                            item,
                            title: sub.title,
                            notes: sub.notes,
                            priority: sub.priority,
                            listID: sub.listID,
                            hasDate: sub.hasDate,
                            dateYMD: sub.dateYMD,
                            dueDateYMD: sub.dueDateYMD,
                            hasTime: sub.hasTime,
                            hour: sub.hour,
                            minute: sub.minute,
                            hasReminder: sub.hasReminder,
                            recurChoice: sub.recurChoice,
                            tagNames: sub.tagNames
                        )
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                VStack(spacing: 5.5) {
                    if !isExpanded && store.calendarDisplayMode == .daylightTimeline {
                        DaylightTimelineView(
                            dayYMD: store.selectedDayYMD,
                            isToday: store.selectedDayYMD == store.todayYMD,
                            isExpanded: false,
                            fillsAvailableHeight: false,
                            calendarReturnLabel: "周历",
                            tasks: store.selectedDayTasks,
                            icsEvents: store.selectedDayIcsEvents,
                            timeZone: store.activeTimeZone,
                            palette: palette,
                            dragSession: dragSession,
                            onEndDragSession: {
                                dragSession.endDrag(coordinator: store, cardSize: cardSize)
                            },
                            onOpenSmartPlan: {
                                presentAfterExpandIfNeeded {
                                    store.isDailyPlanSheetOpen = true
                                }
                            },
                            onResizeTaskDuration: { task, nextMinutes in
                                store.resizeTaskDuration(task, minutes: nextMinutes)
                            },
                            onSwitchToCalendar: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.calendarDisplayMode = .weekOrMonth
                                }
                            },
                            onSelectTask: { tapped in
                                focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                            }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                    } else if !store.isTodayWeekStripCollapsed || !isExpanded {
                        MiniWeekRibbonView(
                            weekDays: store.currentWeekDays,
                            selectedDayYMD: store.selectedDayYMD,
                            todayYMD: store.todayYMD,
                            timeZone: store.activeTimeZone,
                            summaries: store.monthSummaries,
                            palette: palette,
                            showBirthdayHighlight: shouldShowBirthdayFeatures,
                            isAnimatingMorph: visibilityBox.isAnimatingWindowMorph,
                            dragSession: dragSession,
                            isFoldedMonthBanner: isExpanded,
                            onSwitchToTimeline: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    if isExpanded {
                                        store.primaryTab = .schedule
                                        store.scheduleLens = .timeline
                                    } else {
                                        store.calendarDisplayMode = .daylightTimeline
                                    }
                                }
                            },
                            onSelectDay: { nextYMD in
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    store.selectDay(nextYMD)
                                }
                            },
                            onExpandMonth: {
                                withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
                                    store.primaryTab = .schedule
                                    store.scheduleLens = .monthSplit
                                }
                                if !isExpanded {
                                    switchStage(to: .expanded)
                                }
                            }
                        )
                        .clipped()
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    // 恒定存活的任务列表 ScrollView：大小屏切换滚动位置 100% 保留！
                    taskListScrollArea(items: store.filteredTasksForDisplay)
                }
            }

        case .schedule:
            ZStack {
                switch store.scheduleLens {
                case .monthSplit:
                    VStack(spacing: 6) {
                        MonthCalendarFolioView(
                            year: store.viewingYear,
                            month: store.viewingMonth,
                            gridDays: store.monthGridDays,
                            selectedDayYMD: store.selectedDayYMD,
                            todayYMD: store.todayYMD,
                            summaries: store.monthSummaries,
                            icsEventsByDay: store.monthIcsEventsByDay,
                            palette: palette,
                            showBirthdayHighlight: shouldShowBirthdayFeatures,
                            isEmbeddedInScheduleStage: true,
                            dragSession: dragSession,
                            onSwitchToTimeline: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                    store.scheduleLens = .timeline
                                }
                            },
                            onSelectDay: { store.selectDay($0) },
                            onShiftMonth: { store.shiftMonth(by: $0) },
                            onJumpToday: { store.jumpToToday() },
                            onCollapse: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                    store.primaryTab = .today
                                }
                            }
                        )
                        taskListScrollArea(items: store.selectedDayTasks)
                    }
                    .transition(.opacity.combined(with: .offset(x: -8)))

                case .timeline:
                    DaylightTimelineView(
                        dayYMD: store.selectedDayYMD,
                        isToday: store.selectedDayYMD == store.todayYMD,
                        isExpanded: true,
                        fillsAvailableHeight: true,
                        isEmbeddedInScheduleStage: true,
                        calendarReturnLabel: "月历",
                        tasks: store.selectedDayTasks,
                        icsEvents: store.selectedDayIcsEvents,
                        timeZone: store.activeTimeZone,
                        palette: palette,
                        dragSession: dragSession,
                        onEndDragSession: {
                            dragSession.endDrag(coordinator: store, cardSize: cardSize)
                        },
                        onOpenSmartPlan: {
                            presentAfterExpandIfNeeded {
                                store.isDailyPlanSheetOpen = true
                            }
                        },
                        onResizeTaskDuration: { task, nextMinutes in
                            store.resizeTaskDuration(task, minutes: nextMinutes)
                        },
                        onSwitchToCalendar: {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                store.scheduleLens = .monthSplit
                            }
                        },
                        onSelectTask: { tapped in
                            focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                        }
                    )
                    .transition(.opacity)

                case .upcoming14:
                    upcoming14DaysStageView
                        .transition(.opacity.combined(with: .offset(x: 8)))
                }
            }

        case .lists:
            VStack(spacing: 6) {
                listsCategorySelectorStrip

                if case .fruit(let activeFruit) = store.basketFilter, store.isFruitAtelierActive {
                    FourFruitAtelierContainerView(
                        fruit: activeFruit,
                        store: store,
                        palette: palette,
                        cardSize: cardSize,
                        dragSession: dragSession,
                        onSelectTask: { tapped in
                            focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                        }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else if store.basketFilter == .someday {
                    listSignboardBanner(for: store.somedayTasks)
                    somedayTasksStageView
                } else {
                    let visibleItems = store.filteredTasksForDisplay
                    listSignboardBanner(for: visibleItems)
                    taskListScrollArea(items: visibleItems)
                }
            }
            .transition(.opacity.combined(with: .offset(x: 8)))
        }
    }

    // MARK: - 清单签板 `OrchardListSignboardView`（严守 `AGENTS.md`：标签果子一律实色 `solo: true`，右侧标明「亮了 N / M 颗」）

    @ViewBuilder
    private func listSignboardBanner(for items: [TaskItem]) -> some View {
        let doneCount = items.filter { $0.status == .done }.count
        let totalCount = items.count
        let activeFruit: FruitKind? = {
            if case .fruit(let fk) = store.basketFilter { return fk }
            return nil
        }()

        HStack(spacing: 9) {
            ZStack {
                switch store.basketFilter {
                case .all:
                    HStack(spacing: -3) {
                        ForEach([FruitKind.tanghulu, .tennis, .bread]) { fk in
                            FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, tiny: true, palette: palette)
                        }
                    }
                case .inbox:
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.5)
                        .frame(width: 19, height: 19)
                case .someday:
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1.4, dash: [3, 2]))
                        .frame(width: 19, height: 19)
                case .fruit(let fk):
                    FruitEmblemCanvas(kind: fk, size: 22, mode: .flat, solo: true, palette: palette)
                case .customList(let lid):
                    let colHex = store.lists.first(where: { $0.id == lid })?.color ?? "#64748B"
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(hex: colHex))
                        .frame(width: 19, height: 19)
                }
            }
            .frame(width: 22, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(signboardTitleText)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    if store.basketFilter == .someday {
                        Text("\(totalCount) 项")
                            .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.inkSoft)
                    } else if totalCount > 0 {
                        MiniSubtaskSkewerBadge(
                            done: doneCount,
                            total: totalCount,
                            fruit: activeFruit ?? .tanghulu,
                            maxBerries: 4,
                            palette: palette
                        )
                    }
                }

                Text(signboardSubtitleText)
                    .font(.system(size: 9.5, weight: .regular))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if case .fruit(.lemon) = store.basketFilter, !store.overdueTriageQueue.isEmpty {
                OrchardButton("逐条整理", systemImage: "rectangle.stack", variant: .subtleTint, compact: true, palette: palette) {
                    withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                        store.isOverdueTriageOpen = true
                    }
                }
            } else if case .customList(let lid) = store.basketFilter,
                      let target = store.lists.first(where: { $0.id == lid && $0.kind == .custom }) {
                OrchardButton("编辑", systemImage: "slider.horizontal.3", variant: .secondaryPaper, compact: true, palette: palette) {
                    editingCustomList = target
                }
            } else if totalCount == 0 {
                Text("0 项")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
            }
        }
        .padding(.leading, 7)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .background(
            activeFruit.map { palette.fruitTone($0) } ?? palette.card,
            in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(
                    activeFruit.map { palette.fruitCat($0).opacity(0.32) } ?? palette.line,
                    lineWidth: 0.95
                )
        )
    }

    private var signboardTitleText: String {
        switch store.basketFilter {
        case .all: return "今日全部待办"
        case .inbox: return "收集箱"
        case .someday: return "待定事项"
        case .fruit(let fk): return fk.roleTag
        case .customList(let lid):
            return store.lists.first(where: { $0.id == lid })?.name ?? "我的清单"
        }
    }

    private var signboardSubtitleText: String {
        switch store.basketFilter {
        case .all: return "汇总所有分类与清单中的今日待办"
        case .inbox: return "随手记下的未分类待办，可拖动到上方分类整理"
        case .someday: return "暂时不设日期的想法，需要时随时安排到今天"
        case .fruit(let fk): return fk.motto
        case .customList: return "我的清单 · 右键点击任务可移动到其他清单"
        }
    }

    // MARK: - 清单横向导航带（四果磨砂果袋 + 收集箱空心方签 / 自建矿物色签 / 暂缓）

    private var listsCategorySelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                Button {
                    HapticsEngine.tick()
                    withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                        store.basketFilter = .all
                    }
                } label: {
                    let sel = (store.basketFilter == .all)
                    HStack(spacing: 3.5) {
                        Text("全部")
                            .font(.system(size: 10.5, weight: sel ? .semibold : .medium))
                        if store.selectedDayTotalPendingCount > 0 {
                            Text("\(store.selectedDayTotalPendingCount)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .opacity(0.82)
                        }
                    }
                    .foregroundStyle(sel ? (palette.isDark ? palette.ink : palette.brandDeep) : palette.inkSoft)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        ZStack {
                            Capsule(style: .circular).fill(sel ? palette.brandSoft : palette.wellBg)
                            if sel {
                                Capsule(style: .circular)
                                    .strokeBorder(palette.brand.opacity(0.45), lineWidth: 1)
                                    .matchedGeometryEffect(id: "basket_chip_ring", in: basketChipNS)
                            }
                        }
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())

                ForEach(FruitKind.allCases) { fk in
                    let sel = (store.basketFilter == .fruit(fk))
                    let cnt = (fk == .lemon)
                        ? max(store.overdueTriageQueue.count, store.selectedDayPendingByFruit[fk] ?? 0)
                        : (store.selectedDayPendingByFruit[fk] ?? 0)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            store.basketFilter = .fruit(fk)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            FruitEmblemCanvas(kind: fk, size: 11, mode: .flat, solo: true, tiny: true, palette: palette)
                            Text(fk.roleTag)
                                .font(.system(size: 10.5, weight: sel ? .semibold : .medium))
                            if cnt > 0 {
                                Text("\(cnt)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .opacity(0.85)
                            }
                        }
                        .foregroundStyle(sel ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(
                            ZStack {
                                Capsule(style: .circular).fill(sel ? palette.fruitTone(fk) : palette.wellBg)
                                if sel {
                                    Capsule(style: .circular)
                                        .strokeBorder(palette.fruitCat(fk).opacity(0.55), lineWidth: 1)
                                        .matchedGeometryEffect(id: "basket_chip_ring", in: basketChipNS)
                                }
                            }
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }

                listChipButton(
                    isSelected: store.basketFilter == .inbox,
                    label: "收集箱",
                    count: store.inboxPendingCount,
                    isHollowSquare: true
                ) {
                    withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                        store.basketFilter = .inbox
                    }
                }

                ForEach(store.lists.filter { $0.kind == .custom }) { custom in
                    let sel = (store.basketFilter == .customList(custom.id))
                    let customCol = Color(hex: custom.color)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            store.basketFilter = .customList(custom.id)
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(customCol)
                                .frame(width: 8.5, height: 8.5)
                            Text(custom.shortName)
                                .font(.system(size: 10.5, weight: sel ? .semibold : .medium))
                            if let c = custom.pending_count, c > 0 {
                                Text("\(c)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .opacity(0.85)
                            }
                        }
                        .foregroundStyle(sel ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 4)
                        .background(sel ? palette.cardRaised : palette.trayBg, in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(sel ? customCol : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .orchardContextPopover(palette: palette) { dismiss in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(custom.name)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .padding(.horizontal, 8)
                                .padding(.top, 2)
                            OrchardHairline(palette: palette, opacity: 0.72)
                            OrchardMenuRow("重命名或改色…", systemImage: "pencil", palette: palette) {
                                dismiss()
                                editingCustomList = custom
                            }
                            OrchardMenuRow(
                                "删除此清单",
                                confirmTitle: "再点确认删除",
                                systemImage: "trash",
                                isDestructive: true,
                                requiresTwoStepConfirm: true,
                                palette: palette
                            ) {
                                dismiss()
                                store.deleteUserCustomList(id: custom.id)
                            }
                        }
                        .padding(7)
                        .frame(width: 168)
                    }
                }

                listChipButton(
                    isSelected: store.basketFilter == .someday,
                    label: "待定",
                    count: store.somedayTasks.count,
                    isHollowSquare: false
                ) {
                    withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                        store.basketFilter = .someday
                    }
                }
            }
            .padding(.horizontal, 1)
        }
        .frame(height: 27)
    }

    private func listChipButton(
        isSelected: Bool,
        label: String,
        count: Int,
        isHollowSquare: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            HStack(spacing: 3.5) {
                if isHollowSquare {
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .strokeBorder(isSelected ? palette.ink : palette.inkSoft, lineWidth: 1.15)
                        .frame(width: 9, height: 9)
                } else {
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .strokeBorder(isSelected ? palette.ink : palette.inkSoft, style: StrokeStyle(lineWidth: 1.0, dash: [2.2, 1.6]))
                        .frame(width: 9, height: 9)
                }
                Text(label)
                    .font(.system(size: 10.2, weight: isSelected ? .bold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                        .opacity(isSelected ? 0.95 : 0.78)
                }
            }
            .foregroundStyle(isSelected ? palette.ink : palette.inkSoft)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(
                ZStack {
                    Capsule(style: .circular).fill(isSelected ? palette.cardRaised : palette.wellBg)
                    if isSelected {
                        Capsule(style: .circular)
                            .strokeBorder(palette.inkSoft, lineWidth: 1)
                            .matchedGeometryEffect(id: "basket_chip_ring", in: basketChipNS)
                    }
                }
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
    }

    // MARK: - 「近期 14 天」跨日日程流 & 「暂缓清单（Someday）」视图

    private var upcoming14DaysStageView: some View {
        Group {
            if store.upcomingDayGroups.isEmpty {
                VStack(spacing: 7) {
                    Spacer()
                    HStack(spacing: 7) {
                        ForEach([FruitKind.tanghulu, .tennis, .bread]) { fk in
                            FruitEmblemCanvas(kind: fk, size: 17, mode: .flat, solo: true, palette: palette)
                        }
                    }
                    Text("未来 14 天暂无待办排期")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入“下周三下午 3 点汇报”或点「＋」选择日期添加")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.upcomingDayGroups, id: \.ymd) { group in
                            let delta = TimeZoneHelper.diffDays(from: store.todayYMD, to: group.ymd)
                            let cnWeeks = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
                            let dow = TimeZoneHelper.weekday0Sun(forYMD: group.ymd)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text("\(group.ymd) · \(cnWeeks[max(0, min(6, dow))])")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.ink)
                                    Text(delta == 1 ? "明天" : "\(delta) 天后")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(palette.brand)
                                        .padding(.horizontal, 5.5)
                                        .padding(.vertical, 1)
                                        .background(palette.brandSoft, in: Capsule())
                                    Spacer()
                                    Button("查看当天") {
                                        HapticsEngine.tick()
                                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                            store.selectDay(group.ymd)
                                            store.scheduleLens = .monthSplit
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(palette.inkSoft)
                                }
                                .padding(.horizontal, 4)

                                ForEach(group.items) { item in
                                    buildTaskRow(for: item)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var somedayTasksStageView: some View {
        Group {
            if store.somedayTasks.isEmpty {
                VStack(spacing: 7) {
                    Spacer()
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1.4, dash: [4, 2.5]))
                        .frame(width: 24, height: 24)
                    Text("还没有待定事项")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("暂时不确定哪天做的事可以放进「待定」，不占今日列表也不会忘")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if isBatchSelecting {
                            batchActionBar(visibleItems: store.somedayTasks)
                        }
                        ForEach(store.somedayTasks) { item in
                            buildTaskRow(
                                for: item,
                                inlinePrimaryActionTitle: "排回今天",
                                onInlinePrimaryAction: { store.scheduleSomedayTaskToToday(item) }
                            )
                            .id(item.id)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - 多选批量整理条 `.batch-bar`（严守 `AGENTS.md`：全选 / 完成 / 移清单 / 改期［今天·明天·下周一］/ 两步删除）

    @ViewBuilder
    private func batchActionBar(visibleItems: [TaskItem]) -> some View {
        let selectableIDs = Set(visibleItems.filter { !$0.isSyntheticCompletionRow }.map(\.realTaskID))
        let validSelected = batchSelectedIDs.intersection(selectableIDs)
        let allSelected = !selectableIDs.isEmpty && validSelected.count == selectableIDs.count

        HStack(spacing: 5) {
            OrchardCheckbox(
                isOn: Binding(
                    get: { allSelected },
                    set: { next in
                        if next {
                            batchSelectedIDs = selectableIDs
                        } else {
                            batchSelectedIDs.removeAll()
                        }
                        confirmBatchDelete = false
                    }
                ),
                palette: palette
            )

            Text("已选 \(validSelected.count)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.ink)
                .lineLimit(1)

            Spacer(minLength: 2)

            Button("完成") {
                guard !validSelected.isEmpty else { return }
                HapticsEngine.stamp()
                _ = store.performUserBatchAction(taskIDs: validSelected, action: .complete)
                exitBatchSelection()
            }
            .buttonStyle(OrchardPressScaleStyle())
            .font(.system(size: 9.8, weight: .bold))
            .foregroundStyle(validSelected.isEmpty ? palette.inkFaint : palette.brand)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(palette.brandSoft.opacity(validSelected.isEmpty ? 0.35 : 0.88), in: Capsule())
            .disabled(validSelected.isEmpty)

            Button("移动") {
                guard !validSelected.isEmpty else { return }
                HapticsEngine.tick()
                showBatchMovePopover = true
            }
            .buttonStyle(OrchardPressScaleStyle())
            .font(.system(size: 9.8, weight: .semibold))
            .foregroundStyle(validSelected.isEmpty ? palette.inkFaint : palette.inkSoft)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(palette.trayBg, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.85))
            .disabled(validSelected.isEmpty)
            .popover(isPresented: $showBatchMovePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("批量移至清单")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                    OrchardHairline(palette: palette, opacity: 0.72)
                    OrchardMenuRow("收集箱", systemImage: "tray", palette: palette) {
                        showBatchMovePopover = false
                        _ = store.performUserBatchAction(taskIDs: validSelected, action: .moveList(nil))
                        exitBatchSelection()
                    }
                    ForEach(store.lists.filter { $0.kind != .lemon }) { lst in
                        OrchardMenuRow(
                            lst.shortName,
                            systemImage: lst.kind.fruit != nil ? "circle.fill" : "square.fill",
                            accentTint: lst.kind.fruit.map { palette.fruitCat($0) } ?? Color(hex: lst.color),
                            palette: palette
                        ) {
                            showBatchMovePopover = false
                            _ = store.performUserBatchAction(taskIDs: validSelected, action: .moveList(lst.id))
                            exitBatchSelection()
                        }
                    }
                }
                .padding(7)
                .frame(width: 164)
                .orchardPopoverChrome(palette: palette)
            }

            Button("改期") {
                guard !validSelected.isEmpty else { return }
                HapticsEngine.tick()
                showBatchReschedulePopover = true
            }
            .buttonStyle(OrchardPressScaleStyle())
            .font(.system(size: 9.8, weight: .semibold))
            .foregroundStyle(validSelected.isEmpty ? palette.inkFaint : palette.inkSoft)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(palette.trayBg, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.85))
            .disabled(validSelected.isEmpty)
            .popover(isPresented: $showBatchReschedulePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("批量改期（保留原时间）")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                    OrchardHairline(palette: palette, opacity: 0.72)
                    OrchardMenuRow("今天", systemImage: "sun.max", palette: palette) {
                        showBatchReschedulePopover = false
                        _ = store.performUserBatchAction(taskIDs: validSelected, action: .reschedule(targetYMD: store.todayYMD, label: "今天"))
                        exitBatchSelection()
                    }
                    OrchardMenuRow("明天", systemImage: "sunrise", palette: palette) {
                        showBatchReschedulePopover = false
                        let tmr = TimeZoneHelper.shiftYMD(store.todayYMD, days: 1)
                        _ = store.performUserBatchAction(taskIDs: validSelected, action: .reschedule(targetYMD: tmr, label: "明天"))
                        exitBatchSelection()
                    }
                    OrchardMenuRow("下周一", systemImage: "calendar", palette: palette) {
                        showBatchReschedulePopover = false
                        let nextMon = store.nextMondayYMD()
                        _ = store.performUserBatchAction(taskIDs: validSelected, action: .reschedule(targetYMD: nextMon, label: "下周一"))
                        exitBatchSelection()
                    }
                }
                .padding(7)
                .frame(width: 176)
                .orchardPopoverChrome(palette: palette)
            }

            // 严守 `AGENTS.md`：删除默认墨灰素钮，点第一次进入确认才变朱砂，防按键连发
            Button {
                guard !validSelected.isEmpty else { return }
                if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true {
                    return
                }
                if !confirmBatchDelete {
                    HapticsEngine.tick()
                    confirmBatchDelete = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        confirmBatchDelete = false
                    }
                } else {
                    confirmBatchDelete = false
                    HapticsEngine.snap()
                    _ = store.performUserBatchAction(taskIDs: validSelected, action: .delete)
                    exitBatchSelection()
                }
            } label: {
                Text(confirmBatchDelete ? "确认删除" : "删除")
                    .font(.system(size: 9.8, weight: confirmBatchDelete ? .bold : .semibold))
                    .foregroundStyle(
                        validSelected.isEmpty
                            ? palette.inkFaint
                            : (confirmBatchDelete ? palette.onSeal : palette.inkSoft)
                    )
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(confirmBatchDelete ? palette.sealVermilion : palette.trayBg, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(confirmBatchDelete ? Color.clear : palette.line, lineWidth: 0.85)
                    )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .disabled(validSelected.isEmpty)

            OrchardCloseButton(palette: palette) {
                exitBatchSelection()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1)
        )
    }

    // MARK: - 顶栏、提醒条与快捷键层

    @ViewBuilder
    private func inlineReminderAlertBar(_ dueAlert: TaskItem) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(palette.brand)
            Text(dueAlert.title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
            Spacer(minLength: 2)
            Button("完成") {
                HapticsEngine.stamp()
                store.completeFromReminder(dueAlert)
            }
            .buttonStyle(OrchardPressScaleStyle())
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(palette.onBrand)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(palette.brand, in: Capsule())

            Button("延后10分") {
                HapticsEngine.tick()
                store.snoozeReminder(dueAlert, minutes: 10)
            }
            .buttonStyle(OrchardPressScaleStyle())
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(palette.brand)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(palette.brandSoft, in: Capsule())

            OrchardCloseButton(palette: palette) {
                store.dismissReminderAlert(taskID: dueAlert.realTaskID)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(palette.brandSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s)
                .strokeBorder(palette.brand.opacity(0.48), lineWidth: 1)
        )
    }

    private func headerToolbar(isExpanded: Bool) -> some View {
        let parsed = TimeZoneHelper.parseYMD(store.selectedDayYMD) ?? (2026, 12, 24)
        let dow = TimeZoneHelper.weekday0Sun(forYMD: store.selectedDayYMD)
        let cnWeeks = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let weekdayText = cnWeeks[max(0, min(6, dow))]
        let isToday = (store.selectedDayYMD == store.todayYMD)
        let hasSyncDot = (store.storageMode == .online || store.syncErrorBanner != nil || store.failedOutboxCount > 0)
        let almanacInfo = SolarAlmanac.compute(for: store.selectedDayYMD)
        let subCaptionText: String? = {
            if !isToday {
                return "\(parsed.1)月 · 回今天"
            }
            if let comm = headerCommemorativeLabel, shouldShowBirthdayFeatures {
                return comm
            }
            if let alm = almanacInfo {
                return alm.isExactTermDay ? "\(alm.lunarText) · \(alm.currentTerm)" : alm.lunarText
            }
            return nil
        }()

        return HStack(spacing: 6) {
            // 1. 左侧微缩台历锚点（顶部 2.5pt 朱砂眉线 + 浮白瓷底 + 月份星期与农历/节气微题款）
            Button {
                HapticsEngine.tick()
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    store.jumpToToday()
                }
            } label: {
                HStack(spacing: 6) {
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(isDateAnchorHovered ? palette.cardRaised : (isToday ? palette.cardRaised : palette.wellBg))
                            .frame(width: 25, height: 25)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .strokeBorder(
                                        isDateAnchorHovered
                                            ? palette.brand.opacity(0.55)
                                            : (isToday ? palette.lineStrong : palette.line),
                                        lineWidth: 0.9
                                    )
                            )
                            .shadow(color: palette.raisedShadowColor, radius: 1.5, y: 0.8)

                        // 台历顶眉细红线
                        UnevenRoundedRectangle(
                            topLeadingRadius: 6,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 6,
                            style: .continuous
                        )
                        .fill(isToday ? palette.brand : palette.inkFaint.opacity(0.45))
                        .frame(width: 25, height: 3.2)

                        Text("\(parsed.2)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isToday ? palette.ink : palette.inkSoft)
                            .padding(.top, 5.5)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }

                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(weekdayText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                        if let sub = subCaptionText {
                            Text(sub)
                                .font(.system(size: 8.8, weight: (!isToday || almanacInfo?.isExactTermDay == true) ? .semibold : .medium))
                                .foregroundStyle(!isToday ? palette.brand : (almanacInfo?.isExactTermDay == true ? palette.statusJade : palette.inkFaint))
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(OrchardPressScaleStyle())
            .onHover { h in
                isDateAnchorHovered = h
                visibilityBox.setInteractiveHover(h, token: "header_date")
            }
            .help(isToday ? "\(store.selectedDayYMD) \(weekdayText)" : "点击回到今天（\(store.todayYMD)）")

            Spacer(minLength: 2)

            // 2. 中央「灵动岛」精密状态胶囊（与下拉悬浮控制卡共享 islandNS 同源生长）
            DynamicIslandStatusPillView(
                todayTasks: store.todayTasks,
                overdueCount: store.overdueTriageQueue.count,
                focusSession: store.focusSession,
                isFocusLocked: store.isFocusLocked,
                activeFocusMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                boundTaskTitle: store.focusBoundTaskTitle,
                isExpandedPopoverOpen: isDynamicIslandPopoverOpen,
                islandNamespace: islandNS,
                palette: palette
            ) {
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    isDynamicIslandPopoverOpen.toggle()
                    if store.isIncenseCurtainOpen {
                        store.isIncenseCurtainOpen = false
                    }
                }
            }
            .onChange(of: isDynamicIslandPopoverOpen) { _, open in
                visibilityBox.isTopOverlayOpen = open || store.isIncenseCurtainOpen
            }
            .onChange(of: store.isIncenseCurtainOpen) { _, open in
                visibilityBox.isTopOverlayOpen = open || isDynamicIslandPopoverOpen
            }
            .onHover { visibilityBox.setInteractiveHover($0, token: "header_island") }

            Spacer(minLength: 2)

            // 3. 右侧精工器物动作钮（带完备 Hover 抬升与描边）
            HStack(spacing: 4) {
                if !isExpanded {
                    let timelineOn = (store.calendarDisplayMode == .daylightTimeline)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            store.calendarDisplayMode = timelineOn ? .weekOrMonth : .daylightTimeline
                        }
                    } label: {
                        Image(systemName: timelineOn ? "calendar" : "clock")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(timelineOn ? palette.brand : palette.inkSoft)
                    }
                    .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: timelineOn, size: 24))
                    .onHover { visibilityBox.setInteractiveHover($0, token: "header_timeline") }
                    .help(timelineOn ? "切回 7 日周历" : "查看今日时间轴")
                }

                Button {
                    HapticsEngine.snap()
                    switchStage(to: isExpanded ? .compact : .expanded)
                } label: {
                    Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 24))
                .onHover { visibilityBox.setInteractiveHover($0, token: "header_expand") }
                .help(isExpanded ? "收起为简洁视图（⌘E）" : "展开完整视图（⌘E）")

                Button {
                    HapticsEngine.tick()
                    showControlCenterPopover.toggle()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(showControlCenterPopover ? palette.brand : palette.inkSoft)

                        if hasSyncDot {
                            Circle()
                                .fill(
                                    store.syncErrorBanner != nil || store.failedOutboxCount > 0
                                        ? palette.fruitFill(.lemon)
                                        : palette.statusJade
                                )
                                .frame(width: 5, height: 5)
                                .offset(x: 4, y: -4)
                        }
                    }
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: showControlCenterPopover, size: 24))
                .onHover { visibilityBox.setInteractiveHover($0, token: "header_more") }
                .help("菜单：主题外观、窗口置顶、日历工具与同步设置（⌘,）")
                .popover(isPresented: $showControlCenterPopover, arrowEdge: .bottom) {
                    OrchardControlCenterPopover(
                        store: store,
                        palette: palette,
                        isMenuBarPopover: isMenuBarPopover,
                        shouldShowBirthdayFeatures: shouldShowBirthdayFeatures,
                        onDismiss: { showControlCenterPopover = false },
                        onOpenEveningReview: {
                            presentAfterExpandIfNeeded {
                                store.isDailyReviewSheetOpen = true
                            }
                        },
                        onOpenDayPoster: {
                            presentAfterExpandIfNeeded {
                                posterForceBirthdayStyle = false
                                showDayPoster = true
                            }
                        },
                        onOpenCountdownCabinet: {
                            presentAfterExpandIfNeeded {
                                store.isCountdownCabinetOpen = true
                            }
                        },
                        onOpenSealCabinet: {
                            presentAfterExpandIfNeeded {
                                showSealCabinet = true
                            }
                        },
                        onOpenSmartPlanner: {
                            presentAfterExpandIfNeeded {
                                store.isDailyPlanSheetOpen = true
                            }
                        },
                        onCreateNewCustomList: {
                            if effectiveStage != .expanded {
                                switchStage(to: .expanded)
                            }
                            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                store.primaryTab = .lists
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                                showNewCustomListPopover = true
                            }
                        },
                        onOpenTrash: {
                            presentAfterExpandIfNeeded {
                                store.isTrashSheetOpen = true
                            }
                        },
                        onOpenSettings: { openSettingsStudio(tab: .appearance) }
                    )
                }
            }
        }
        .frame(height: 30)
    }

    @ViewBuilder
    private func keyboardShortcutsLayer(isExpanded: Bool) -> some View {
        Group {
            Button("") {
                guard !store.isBirthdayCeremonyPresented else { return }
                captureFocusToken += 1
            }
            .keyboardShortcut("n", modifiers: .command)
            .opacity(0)

            Button("") {
                guard !store.isBirthdayCeremonyPresented else { return }
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    store.isCommandPaletteOpen.toggle()
                }
            }
            .keyboardShortcut("k", modifiers: .command)
            .opacity(0)

            Button("") {
                guard !store.isBirthdayCeremonyPresented else { return }
                switchStage(to: isExpanded ? .compact : .expanded)
            }
            .keyboardShortcut("e", modifiers: .command)
            .opacity(0)

            Button("") {
                guard !store.isBirthdayCeremonyPresented else { return }
                openSettingsStudio()
            }
            .keyboardShortcut(",", modifiers: .command)
            .opacity(0)

            if let topUndo = store.undoStack.first, !store.isBirthdayCeremonyPresented {
                Button("") {
                    HapticsEngine.snap()
                    store.performUndo(topUndo)
                }
                .keyboardShortcut("z", modifiers: .command)
                .opacity(0)
            }

            if store.isBirthdayCeremonyPresented || store.activeSealCeremonyTitle != nil || store.isCommandPaletteOpen || store.isOverdueTriageOpen || store.isIncenseCurtainOpen || isDynamicIslandPopoverOpen || isBatchSelecting {
                Button("") {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        if store.isBirthdayCeremonyPresented {
                            store.dismissBirthdayOpeningCeremony(markUnsealed: true)
                        } else if store.activeSealCeremonyTitle != nil {
                            store.dismissSealCeremony()
                        } else if store.isCommandPaletteOpen {
                            store.isCommandPaletteOpen = false
                        } else if store.isOverdueTriageOpen {
                            store.isOverdueTriageOpen = false
                        } else if isDynamicIslandPopoverOpen || store.isIncenseCurtainOpen {
                            isDynamicIslandPopoverOpen = false
                            store.isIncenseCurtainOpen = false
                        } else if isBatchSelecting {
                            exitBatchSelection()
                        }
                    }
                }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
            }
        }
        .frame(width: 0, height: 0)
    }

    // MARK: - 任务定位跳转

    private func focusAndHighlightTask(_ tapped: TaskItem, scrollProxy: ScrollViewProxy) {
        HapticsEngine.tick()
        exitBatchSelection()
        if tapped.bucket == .someday {
            if effectiveStage != .expanded {
                switchStage(to: .expanded)
            }
            store.primaryTab = .lists
            store.basketFilter = .someday
        } else {
            if let ymd = TimeZoneHelper.ymd(of: tapped.effectiveISO, in: store.activeTimeZone) {
                if store.selectedDayYMD != ymd {
                    store.selectDay(ymd)
                }
            } else if store.selectedDayYMD != store.todayYMD {
                store.jumpToToday()
            }
            if store.primaryTab == .lists {
                store.primaryTab = .today
            }
            if store.basketFilter != .all {
                store.basketFilter = .all
            }
            if store.taskListDisplayMode != .stream {
                store.taskListDisplayMode = .stream
            }
        }
        if tapped.status == .done && !store.isShowingFoldedCompleted && store.foldedCompletedCountForSelectedDay > 0 {
            store.isShowingFoldedCompleted = true
        }
        highlightedTaskID = tapped.id
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            scrollProxy.scrollTo(tapped.id, anchor: .center)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if highlightedTaskID == tapped.id {
                highlightedTaskID = nil
            }
        }
    }

    // MARK: - 任务滚动列表、场景化文房空态与内联已完成折叠行（零系统灰滚动条）

    @ViewBuilder
    private var contextualEmptyListCard: some View {
        if store.primaryTab == .lists {
            switch store.basketFilter {
            case .fruit(.lemon):
                VStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .lemon, size: 20, mode: .flat, solo: true, palette: palette)
                    Text("没有逾期任务")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("所有待办都在计划内")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                }
            case .fruit(let fk):
                VStack(spacing: 6) {
                    FruitEmblemCanvas(kind: fk, size: 20, mode: .flat, solo: true, palette: palette)
                    Text("暂无「\(fk.roleTag)」待办")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入即可添加到「\(fk.roleTag)」")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                }
            case .inbox:
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.4)
                        .frame(width: 18, height: 18)
                    Text("收集箱为空")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("随手记下的未分类待办会显示在这里")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                }
            case .customList(let lid):
                let lst = store.lists.first(where: { $0.id == lid })
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color(hex: lst?.color ?? "#64748B"))
                        .frame(width: 18, height: 18)
                    Text("「\(lst?.shortName ?? "此清单")」暂无待办")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入或点「＋」即可添加到此清单")
                        .font(.system(size: 10, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                }
            default:
                defaultDayEmptyContent
            }
        } else {
            defaultDayEmptyContent
        }
    }

    private var defaultDayEmptyContent: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(FruitKind.allCases) { fk in
                    FruitEmblemCanvas(kind: fk, size: 18, mode: .flat, solo: true, palette: palette)
                }
            }
            .opacity(0.88)
            Text(store.selectedDayYMD == store.todayYMD ? "今天暂无待办安排" : "这一天暂无待办安排")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.inkFaint)
            Button {
                HapticsEngine.tick()
                captureFocusToken += 1
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("添加一条待办")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(palette.brandDeep)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(palette.brandSoft, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.brand.opacity(0.32), lineWidth: 0.9))
            }
            .buttonStyle(OrchardPressScaleStyle())
        }
    }

    private func scrollToNewlyCreatedTask(_ created: TaskItem, scrollProxy: ScrollViewProxy) {
        highlightedTaskID = created.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
            withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                scrollProxy.scrollTo(created.id, anchor: .bottom)
            }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            if highlightedTaskID == created.id {
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    highlightedTaskID = nil
                }
            }
        }
    }

    private func taskListScrollArea(items: [TaskItem]) -> some View {
        let pendingItems = items.filter { $0.status != .done }
        let doneItems = items.filter { $0.status == .done }
        let totalDoneCount = max(store.foldedCompletedCountForSelectedDay, doneItems.count)
        let isCompactStage = (effectiveStage == .compact)
        let localDrawerOpen: Bool = {
            if isCompactStage {
                return pendingItems.isEmpty ? !expandedDoneCollapsed : compactDoneExpanded
            } else {
                return !expandedDoneCollapsed
            }
        }()
        let isDoneExpanded: Bool = {
            if store.foldedCompletedCountForSelectedDay > 0 {
                return store.isShowingFoldedCompleted && localDrawerOpen
            }
            return !doneItems.isEmpty && localDrawerOpen
        }()
        let rowSignature = items.map { "\($0.id):\($0.status.rawValue):\($0.subtasks.done)/\($0.subtasks.total)" }

        return VStack(spacing: 4) {
            if !store.undoStack.isEmpty && !(isDynamicIslandPopoverOpen || store.isIncenseCurtainOpen) {
                StackedUndoToastOverlay(
                    tickets: store.undoStack,
                    palette: palette,
                    onUndo: { ticket in
                        withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                            store.performUndo(ticket)
                        }
                    },
                    onDismiss: { id in
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            store.dismissUndo(id)
                        }
                    }
                )
            }

            if isBatchSelecting && !items.isEmpty {
                batchActionBar(visibleItems: items)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if items.isEmpty && store.foldedCompletedCountForSelectedDay == 0 {
                contextualEmptyListCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isCaptureDockActive {
                            captureDismissToken += 1
                        }
                    }
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        // 1. 待办任务流
                        ForEach(pendingItems) { item in
                            buildTaskRow(for: item)
                                .id(item.id)
                                .transition(
                                    .asymmetric(
                                        insertion: .opacity.combined(with: .offset(y: 6)),
                                        removal: .opacity.combined(with: .scale(scale: 0.98))
                                    )
                                )
                        }

                        // 2. 已完成折叠抽屉眉栏（严格置于已完成任务上方，小窗默认优雅折叠避免半行截断，点击平滑展开/收起）
                        if totalDoneCount > 0 {
                            Button {
                                HapticsEngine.tick()
                                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                    if isDoneExpanded {
                                        if isCompactStage && !pendingItems.isEmpty {
                                            compactDoneExpanded = false
                                        } else {
                                            expandedDoneCollapsed = true
                                        }
                                    } else {
                                        if store.foldedCompletedCountForSelectedDay > 0 && !store.isShowingFoldedCompleted {
                                            store.toggleShowFoldedCompleted()
                                        }
                                        if isCompactStage && !pendingItems.isEmpty {
                                            compactDoneExpanded = true
                                        } else {
                                            expandedDoneCollapsed = false
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(isCompletedHeaderHovered ? palette.ink : palette.inkFaint)
                                        .rotationEffect(.degrees(isDoneExpanded ? 90 : 0))

                                    Text("已完成 \(totalDoneCount) 项")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(isCompletedHeaderHovered ? palette.ink : palette.inkSoft)

                                    Rectangle()
                                        .fill(palette.line.opacity(0.65))
                                        .frame(height: 0.8)

                                    Text(isDoneExpanded ? "收起" : "展开")
                                        .font(.system(size: 9.8, weight: .semibold))
                                        .foregroundStyle(isCompletedHeaderHovered ? palette.brand : palette.inkFaint)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 6)
                                .background(
                                    isCompletedHeaderHovered ? palette.wellBg.opacity(0.75) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { isCompletedHeaderHovered = $0 }
                            .padding(.top, pendingItems.isEmpty ? 0 : 4)
                        }

                        // 3. 展开态下的已完成任务流
                        if isDoneExpanded {
                            ForEach(doneItems) { item in
                                buildTaskRow(for: item)
                                    .id(item.id)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }

                        Color.clear
                            .frame(height: 12)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if isCaptureDockActive {
                                    captureDismissToken += 1
                                }
                            }
                    }
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                    .animation(reduceMotion ? nil : OrchardMotion.listSpring, value: rowSignature)
                    .animation(reduceMotion ? nil : OrchardMotion.listSpring, value: store.expandedSubtaskParentIDs)
                }
            }
        }
        .animation(reduceMotion ? nil : OrchardMotion.snappy, value: isBatchSelecting)
        .animation(reduceMotion ? nil : OrchardMotion.listSpring, value: store.undoStack.map(\.id))
    }

    private func buildTaskRow(
        for item: TaskItem,
        inlinePrimaryActionTitle: String? = nil,
        onInlinePrimaryAction: (() -> Void)? = nil
    ) -> some View {
        let rid = item.realTaskID
        return TaskRowView(
            task: item,
            subtasks: store.subtasksByParent[item.id] ?? [],
            isSubtasksExpanded: store.expandedSubtaskParentIDs.contains(item.id),
            isSubtasksRecentlyCleared: store.recentlyClearedSubtaskParentID == item.id,
            isHighlighted: highlightedTaskID == item.id || store.highlightedTaskID == rid,
            isPendingSealPrompt: store.pendingSealPromptTaskID == rid,
            isPendingServeSetup: store.pendingServeRuleTaskID == rid,
            isBatchMode: isBatchSelecting,
            isBatchSelected: batchSelectedIDs.contains(rid),
            inlinePrimaryActionTitle: inlinePrimaryActionTitle,
            todayYMD: store.todayYMD,
            timeZone: store.activeTimeZone,
            lists: store.lists,
            availableTags: store.tags,
            palette: palette,
            cardSize: cardSize,
            dragSession: dragSession,
            onEndDragSession: {
                dragSession.endDrag(coordinator: store, cardSize: cardSize)
            },
            onToggleBatchSelect: {
                if batchSelectedIDs.contains(rid) {
                    batchSelectedIDs.remove(rid)
                } else {
                    batchSelectedIDs.insert(rid)
                }
                confirmBatchDelete = false
            },
            onEnterBatchMode: {
                withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.84)) {
                    isBatchSelecting = true
                    if !item.isSyntheticCompletionRow {
                        batchSelectedIDs = [rid]
                    }
                }
            },
            onInlinePrimaryAction: onInlinePrimaryAction,
            onAiDecompose: { title, notes in
                let onlineSess: AuthSession? = (store.storageMode == .online) ? store.authSession : nil
                let remoteTaskID: Int? = (store.storageMode == .online && rid > 0) ? rid : nil
                let res = await store.aiClient.decomposeTaskGoal(
                    taskID: remoteTaskID,
                    title: title,
                    notes: notes,
                    onlineSession: onlineSess,
                    directConfig: store.aiConfig,
                    directApiKey: store.loadSavedAiApiKey()
                )
                return res.steps
            },
            onCommitDecomposedSteps: { steps in
                _ = store.commitDecomposedSubtasks(for: item, steps: steps)
            },
            onPinAsCountdown: { nextTitle, nextNotes, nextListID in
                let target = TimeZoneHelper.ymd(of: item.due_at ?? item.plan_at, in: store.activeTimeZone) ?? store.selectedDayYMD
                let fk = store.lists.first(where: { $0.id == nextListID })?.kind.fruit ?? item.fruitKind ?? .tanghulu
                _ = store.saveCountdown(
                    title: nextTitle,
                    targetYMD: target,
                    recurrence: .none,
                    fruitKind: fk,
                    isPinned: true,
                    notes: nextNotes
                )
            },
            chainMembersProvider: {
                store.chainMembers(for: item)
            },
            onSelectChainMember: { targetMember in
                store.focusAndHighlightTask(targetMember)
            },
            onAppendChainContinuation: { contTitle in
                _ = store.appendContinuationTask(after: item, title: contTitle)
            },
            onUnlinkChain: {
                store.unlinkTaskFromChain(item)
            },
            onReorderSubtasks: { orderedIDs in
                store.reorderSubtasks(parentID: rid, orderedSubtaskIDs: orderedIDs)
            },
            onRenameSubtask: { subTask, nextSubTitle in
                store.updateTask(subTask, title: nextSubTitle)
            },
            onDeleteSubtask: { subTask in
                store.deleteTaskWithEraser(subTask)
            },
            onSealProject: {
                store.sealTanghuluProject(item)
            },
            onApplyServePreset: { preset in
                store.applyTennisServePreset(item, preset: preset)
            },
            onSliceLemonIcebreaker: { startFiveMin in
                _ = store.sliceLemonIcebreaker(item, startFiveMinFocus: startFiveMin)
            },
            onMoveToSomeday: {
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.moveTaskToSomeday(item)
                }
            },
            onSaveDetailedEdit: { sub in
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.applyDetailedTaskEdit(
                        item,
                        title: sub.title,
                        notes: sub.notes,
                        priority: sub.priority,
                        listID: sub.listID,
                        hasDate: sub.hasDate,
                        dateYMD: sub.dateYMD,
                        dueDateYMD: sub.dueDateYMD,
                        hasTime: sub.hasTime,
                        hour: sub.hour,
                        minute: sub.minute,
                        hasReminder: sub.hasReminder,
                        recurChoice: sub.recurChoice,
                        tagNames: sub.tagNames
                    )
                }
            },
            onToggleComplete: { t, sx, sy in
                store.toggleComplete(t, sourceNormX: sx, sourceNormY: sy)
            },
            onToggleExpandSubtasks: {
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    if store.expandedSubtaskParentIDs.contains(item.id) {
                        store.expandedSubtaskParentIDs.remove(item.id)
                    } else {
                        store.expandedSubtaskParentIDs.insert(item.id)
                    }
                }
            },
            onAddSubtask: { subTitle in
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    _ = store.createTask(draft: TaskDraft(
                        title: subTitle,
                        list_id: item.list_id,
                        parent_id: item.id
                    ))
                }
            },
            onReschedule: { offset in
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.rescheduleTask(item, dayOffsetFromToday: offset)
                }
            },
            onMoveList: { lid in
                // 严守 `AGENTS.md`：移到原清单是空操作、不断延续链
                guard item.list_id != lid else { return }
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.updateTask(item, listID: .some(lid))
                }
            },
            onSaveEdit: { nextTitle, nextNotes, nextPrio, nextListID in
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.updateTask(item, title: nextTitle, notes: nextNotes, listID: .some(nextListID), priority: nextPrio)
                }
            },
            onFocusTask: {
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    store.toggleFocusZipper(locked: true, taskTitle: item.title, taskID: rid)
                }
            },
            onEraseDelete: {
                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                    store.deleteTaskWithEraser(item)
                }
            }
        )
    }

    private func openSettingsStudio(tab: StorageSettingsSheet.SettingsTab = .appearance) {
        settingsInitialTab = tab
        presentAfterExpandIfNeeded {
            showSettings = true
        }
    }

    private func switchStage(to next: WorkspaceCoordinator.CardStage) {
        let resolvedNext: WorkspaceCoordinator.CardStage = isMenuBarPopover
            ? ((next == .edgeRibbon || next == .focusPill) ? .compact : next)
            : next

        // 1. 在同一帧 t = 0 同步起跑宿主窗口 120Hz CADisplayLink / NSPopover 外框插值，彻底根除 RunLoop 1 帧滞后！
        onRequestStageResize?(resolvedNext)

        // 2. 在同一帧提交 SwiftUI 同源三次贝塞尔 Transaction（含收起为 compact 时的筛选归位）
        withAnimation(reduceMotion ? nil : OrchardMotion.stageMorph) {
            if resolvedNext == .compact {
                if store.basketFilter != .all { store.basketFilter = .all }
                if store.primaryTab != .today { store.primaryTab = .today }
            }
            if isMenuBarPopover {
                store.popoverStage = resolvedNext
            } else {
                store.desktopStage = resolvedNext
            }
        }
    }
}
