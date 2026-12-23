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
    @ViewState private var showSettings: Bool = false
    @ViewState private var showControlCenterPopover: Bool = false
    @ViewState private var showSealCabinet: Bool = false
    @ViewState private var showDayPoster: Bool = false
    @ViewState private var posterForceBirthdayStyle: Bool = false
    @ViewState private var showNewCustomListPopover: Bool = false
    @ViewState private var showManageCustomListsPopover: Bool = false
    @ViewState private var editingCustomList: TaskList? = nil
    @ViewState private var showCommemorativePopover: Bool = false
    @ViewState private var isCommemorativeCountdownHovered: Bool = false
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

    public init(
        store: WorkspaceCoordinator,
        isMenuBarPopover: Bool = false,
        visibilityBox: SurfaceVisibilityBox? = nil,
        onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)? = nil,
        onRequestDockEdge: (() -> Void)? = nil,
        onRequestClosePopover: (() -> Void)? = nil
    ) {
        self.store = store
        self.isMenuBarPopover = isMenuBarPopover
        self.visibilityBox = visibilityBox ?? SurfaceVisibilityBox(isSurfaceVisible: true, ownsGlobalSheets: true)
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
                    openSettingsStudio()
                case .sealCabinet:
                    ensureExpandedForTallModal()
                    showSealCabinet = true
                case .dayPoster:
                    ensureExpandedForTallModal()
                    posterForceBirthdayStyle = false
                    showDayPoster = true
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
        ZStack {
            switch effectiveStage {
            case .edgeRibbon:
                edgeBreathingRibbonBody
            case .focusPill:
                FocusIncensePillStageView(
                    focusSession: store.focusSession,
                    durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                    boundTaskTitle: store.focusBoundTaskTitle,
                    palette: palette,
                    themeStyle: store.themeStyle,
                    paperOpacity: store.paperOpacity,
                    onExpandBack: {
                        store.exitFocusPill()
                        onRequestStageResize?(store.desktopStage)
                    },
                    onStopFocus: {
                        store.toggleFocusZipper(locked: false)
                        onRequestStageResize?(store.desktopStage)
                    },
                    onHideDesktop: {
                        store.hideDesktopSticker()
                    }
                )
            case .compact, .expanded:
                mainCardBody
            }
        }
        .sheet(isPresented: $showSettings) {
            StorageSettingsSheet(
                store: store,
                palette: palette,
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
                    .fill(store.isFocusLocked ? palette.fruitFill(.tennis) : palette.brand)
                    .frame(width: 6, height: 6)

                ForEach(Array(fruits.enumerated()), id: \.element.id) { idx, fk in
                    let approxSlotY: CGFloat = 34 + CGFloat(idx) * 25
                    let magSize = reduceMotion ? 14.0 : Self.gaussianDockFruitSize(hoverY: ribbonHoverY, slotCenterY: approxSlotY)
                    Button {
                        HapticsEngine.snap()
                        store.primaryTab = .lists
                        store.basketFilter = .fruit(fk)
                        switchStage(to: .expanded)
                    } label: {
                        FruitEmblemCanvas(kind: fk, size: magSize, mode: .flat, solo: true, tiny: magSize < 19, palette: palette)
                            .frame(width: 24, height: 23)
                    }
                    .buttonStyle(.plain)
                    .help("查看「\(fk.label)」清单（待办 \(store.selectedDayPendingByFruit[fk] ?? 0) 项）")
                }

                Rectangle()
                    .fill(palette.stickCore)
                    .frame(width: 2, height: 20)

                Text("\(pendingCount)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.ink)
            }
            .padding(.vertical, 8)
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
                    .font(.system(size: 10.5, weight: .bold, design: .serif))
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
                    trackHoverRim: true,
                    visualIntensity: store.ambientVisualIntensity,
                    particleKind: store.currentAtmosphericParticle,
                    timeZone: store.activeTimeZone,
                    isSurfaceVisible: visibilityBox.canRunContinuousAnimation
                )

                InkBloomCanvasOverlay(bursts: store.inkBlooms)

                VStack(spacing: isExpanded ? 6.5 : 6) {
                    // 1. 精炼顶栏
                    headerToolbar(isExpanded: isExpanded)

                    // 2. 今日立体竹签进度串
                    ProgressSkewerView(
                        tasks: store.todayTasks,
                        arrivingKeys: store.arrivingKeys,
                        palette: palette,
                        maxVisible: isExpanded ? 9 : 7,
                        orbSize: isExpanded ? 21.5 : 20.5,
                        cardSize: cardSize,
                        showWishCandleFlames: shouldShowBirthdayFeatures,
                        allowContinuousAnimation: canAnimateAtmosphere,
                        onSelectTask: { tapped in
                            focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                        },
                        onOpenFruitAtelier: { fk in
                            store.enterFruitAtelier(fk, expandStage: false)
                            if !isExpanded {
                                switchStage(to: .expanded)
                            }
                        },
                        onTapSummaryCounter: {
                            ensureExpandedForTallModal()
                            posterForceBirthdayStyle = false
                            showDayPoster = true
                        },
                        onReportNextTailSlotNorm: { nx, ny in
                            store.updateNextSkewerTailSlotNorm(x: nx, y: ny)
                        },
                        onInteractiveHoverChanged: { h in
                            visibilityBox.updateInteractiveHover(h)
                        }
                    )

                    // 2a. 置顶倒数日横幅
                    if store.pinnedCountdowns.count >= 2 || (!shouldShowBirthdayFeatures && !store.pinnedCountdowns.isEmpty) {
                        CountdownPinnedRibbonView(
                            pinnedItems: store.pinnedCountdowns,
                            todayYMD: store.todayYMD,
                            palette: palette
                        ) {
                            ensureExpandedForTallModal()
                            store.isCountdownCabinetOpen = true
                        }
                    }

                    // 2b. 准点提醒内联条
                    if let dueAlert = store.activeReminderAlerts.first {
                        inlineReminderAlertBar(dueAlert)
                    }

                    // 2c. 专注拉链舱
                    if store.isFocusLocked || store.isFocusZipperExpanded {
                        ZipperFocusCapsule(
                            isLocked: store.isFocusLocked,
                            focusSession: store.focusSession,
                            durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                            palette: palette,
                            onToggleLock: { locked in
                                store.toggleFocusZipper(locked: locked)
                                if !locked {
                                    store.isFocusZipperExpanded = false
                                }
                            },
                            onOpenIncenseCurtain: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84)) {
                                    store.isIncenseCurtainOpen = true
                                }
                            },
                            onShrinkToPill: isMenuBarPopover ? nil : {
                                store.enterFocusPill()
                                onRequestStageResize?(.focusPill)
                            },
                            onCollapseIdleBar: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                                    store.isFocusZipperExpanded = false
                                }
                            }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }

                    // 3. 核心内容主舞台
                    if isExpanded {
                        expandedPrimaryNavRow
                        expandedSinglePrimaryStage(scrollProxy: scrollProxy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        compactPrimaryStage(scrollProxy: scrollProxy)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    // 4. 锁高 32pt 结构化速记框（修复邮箱 `@` / `!` 丢属性 bug）
                    QuickCaptureBarView(
                        lists: store.lists,
                        tags: store.tags,
                        todayYMD: store.selectedDayYMD,
                        defaultCreateListID: activeCreateDefaultListID,
                        timeZone: store.activeTimeZone,
                        palette: palette,
                        onOpenPalette: {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                store.isCommandPaletteOpen = true
                            }
                        },
                        onOpenAiComposer: { seed in
                            ensureExpandedForTallModal()
                            store.aiComposerSeedText = seed
                            store.isAiComposerOpen = true
                        },
                        onCreateDetailedTask: { sub in
                            _ = store.createDetailedTask(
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
                            )
                            store.triggerInkBloom(normX: 0.16, normY: 0.90, colorHex: palette.brandHex)
                        },
                        onSubmitStructured: { raw, overrides in
                            store.quickAdd(rawInput: raw, overrides: overrides)
                            store.triggerInkBloom(normX: 0.45, normY: 0.92, colorHex: palette.brandHex)
                        },
                        onSubmitText: { raw in
                            store.quickAdd(rawInput: raw)
                            store.triggerInkBloom(normX: 0.45, normY: 0.92, colorHex: palette.brandHex)
                        }
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(width: isExpanded ? 404 : 368)

                // Layer 5：前景动效、专注焚香幕、逾期叠卡、搜索面板与三幕生日贺卡
                BirthdayGoldConfettiOverlay(bursts: store.birthdaySparkleBursts)

                if let flight = store.activeFlight {
                    FlyingFruitArcOverlay(event: flight, palette: palette)
                }

                if store.celebrationSealVisible {
                    TodayClearedSealOverlay(
                        isFestiveBirthday: shouldShowBirthdayFeatures,
                        palette: palette
                    )
                    .allowsHitTesting(false)
                }

                if let ceremonyTitle = store.activeSealCeremonyTitle {
                    TanghuluSealCeremonyOverlay(projectTitle: ceremonyTitle, palette: palette) {
                        store.dismissSealCeremony()
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(58)
                }

                PendulumDraggingTaskOverlay(dragSession: dragSession, palette: palette)

                if store.isFocusLocked && store.isIncenseCurtainOpen {
                    IncenseZenCurtainView(
                        focusSession: store.focusSession,
                        durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                        boundTaskTitle: store.focusBoundTaskTitle,
                        palette: palette,
                        allowContinuousAnimation: visibilityBox.canRunContinuousAnimation,
                        onCollapseCurtain: {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                store.isIncenseCurtainOpen = false
                            }
                        },
                        onShrinkToPill: {
                            store.isIncenseCurtainOpen = false
                            if !isMenuBarPopover {
                                store.enterFocusPill()
                                onRequestStageResize?(.focusPill)
                            }
                        },
                        onUnlockStop: {
                            store.toggleFocusZipper(locked: false)
                        }
                    )
                    .padding(6)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(50)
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

                VStack {
                    Spacer()
                    StackedUndoToastOverlay(
                        tickets: store.undoStack,
                        palette: palette,
                        onUndo: { store.performUndo($0) },
                        onDismiss: { store.dismissUndo($0) }
                    )
                    .padding(.horizontal, 14)
                    .padding(.bottom, 46)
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
                        .onChange(of: rootGeo.size) { _, next in cardSize = next }
                }
            )
            .background(keyboardShortcutsLayer(isExpanded: isExpanded))
            .clipped()
        }
    }

    // MARK: - 展卷态一级导航带（`今日 | 日程 | 清单` + 当前视角专属右侧透镜）

    private var expandedPrimaryNavRow: some View {
        HStack(spacing: 5) {
            HStack(spacing: 2) {
                ForEach(PrimaryWorkspaceTab.allCases) { tab in
                    let active = (store.primaryTab == tab)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            store.primaryTab = tab
                            if tab == .today && store.basketFilter != .all {
                                store.basketFilter = .all
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(tab.label)
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                            if tab == .today && store.selectedDayTotalPendingCount > 0 {
                                Text("\(store.selectedDayTotalPendingCount)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .opacity(active ? 0.95 : 0.72)
                            } else if tab == .lists && !store.overdueTriageQueue.isEmpty {
                                Circle()
                                    .fill(active ? palette.onBrand : palette.fruitCat(.lemon))
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(active ? palette.onBrand : palette.inkSoft)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background {
                            if active {
                                Capsule()
                                    .fill(palette.brand)
                                    .matchedGeometryEffect(id: "primary_stage_pill", in: primaryTabNS)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(palette.card.opacity(0.90), in: Capsule())
            .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))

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
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(palette.card.opacity(0.86), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.85))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .help(store.isTodayWeekStripCollapsed ? "展开 7 日周历条" : "收起周历条，获得更大待办视口")
                }

                HStack(spacing: 2) {
                    ForEach(WorkspaceCoordinator.TaskListDisplayMode.allCases, id: \.rawValue) { mode in
                        let active = (store.taskListDisplayMode == mode)
                        Button {
                            HapticsEngine.tick()
                            exitBatchSelection()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                store.taskListDisplayMode = mode
                            }
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: mode == .quadrantMatrix ? "square.grid.2x2" : "list.bullet")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(mode.label)
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium))
                            }
                            .foregroundStyle(active ? palette.ink : palette.inkSoft)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(palette.cardRaised)
                                        .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 0.9))
                                        .shadow(color: Color.black.opacity(palette.isDark ? 0.24 : 0.05), radius: 1.5, y: 0.8)
                                        .matchedGeometryEffect(id: "right_lens_today", in: rightLensNS)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.trayBg, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))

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
                                        Capsule()
                                            .fill(palette.cardRaised)
                                            .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 0.9))
                                            .shadow(color: Color.black.opacity(palette.isDark ? 0.24 : 0.05), radius: 1.5, y: 0.8)
                                            .matchedGeometryEffect(id: "right_lens_sched", in: rightLensNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.trayBg, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))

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
                        .foregroundStyle(listOn ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background {
                            if listOn {
                                Capsule()
                                    .fill(palette.cardRaised)
                                    .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 0.9))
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
                        .foregroundStyle(!listOn ? palette.fruitCat(activeFruit) : palette.inkSoft)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background {
                            if !listOn {
                                Capsule()
                                    .fill(palette.fruitTone(activeFruit))
                                    .overlay(Capsule().strokeBorder(palette.fruitCat(activeFruit).opacity(0.75), lineWidth: 0.9))
                                    .matchedGeometryEffect(id: "right_lens_fruit", in: rightLensNS)
                            }
                        }
                    }
                    .padding(2)
                    .background(palette.trayBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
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

    // MARK: - 展卷态单一主舞台（`今日` / `日程` / `清单`）

    @ViewBuilder
    private func expandedSinglePrimaryStage(scrollProxy: ScrollViewProxy) -> some View {
        switch store.primaryTab {
        case .today:
            if store.taskListDisplayMode == .quadrantMatrix {
                EisenhowerMatrixView(
                    tasks: store.selectedDayTasks.filter {
                        !($0.status == .done && !store.isShowingFoldedCompleted && store.foldedCompletedCountForSelectedDay > 0)
                    },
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
                        store.isIncenseCurtainOpen = true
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
            } else {
                VStack(spacing: 6) {
                    if !store.isTodayWeekStripCollapsed {
                        MiniWeekRibbonView(
                            weekDays: store.currentWeekDays,
                            selectedDayYMD: store.selectedDayYMD,
                            todayYMD: store.todayYMD,
                            timeZone: store.activeTimeZone,
                            summaries: store.monthSummaries,
                            palette: palette,
                            showBirthdayHighlight: shouldShowBirthdayFeatures,
                            dragSession: dragSession,
                            isFoldedMonthBanner: true,
                            onSwitchToTimeline: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                    store.primaryTab = .schedule
                                    store.scheduleLens = .timeline
                                }
                            },
                            onSelectDay: { store.selectDay($0) },
                            onExpandMonth: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                    store.primaryTab = .schedule
                                    store.scheduleLens = .monthSplit
                                }
                            }
                        )
                    }
                    taskListScrollArea(items: store.filteredTasksForDisplay)
                }
            }

        case .schedule:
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
                        ensureExpandedForTallModal()
                        store.isDailyPlanSheetOpen = true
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

            case .upcoming14:
                upcoming14DaysStageView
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
                } else if store.basketFilter == .someday {
                    listSignboardBanner(for: store.somedayTasks)
                    somedayTasksStageView
                } else {
                    let visibleItems = store.filteredTasksForDisplay
                    listSignboardBanner(for: visibleItems)
                    taskListScrollArea(items: visibleItems)
                }
            }
        }
    }

    // MARK: - 清单签板 `OrchardListSignboardView`（严守 `AGENTS.md`：标签果子一律实色 `solo: true`，右侧标明「亮了 N / M 颗」）

    @ViewBuilder
    private func listSignboardBanner(for items: [TaskItem]) -> some View {
        let doneCount = items.filter { $0.status == .done }.count
        let totalCount = items.count

        HStack(spacing: 9) {
            // 签板左侧纹章与下方任务行勾选钮同轴对齐
            ZStack {
                switch store.basketFilter {
                case .all:
                    HStack(spacing: -3) {
                        ForEach([FruitKind.tanghulu, .tennis, .bread]) { fk in
                            FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, tiny: true, palette: palette)
                        }
                    }
                case .inbox:
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                case .someday:
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(palette.trayBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                        )
                        .frame(width: 20, height: 20)
                case .fruit(let fk):
                    // 糖葫芦在签板上只画一颗山楂（`solo: true`，严守 `AGENTS.md`）
                    FruitEmblemCanvas(kind: fk, size: 24, mode: .flat, solo: true, palette: palette)
                case .customList(let lid):
                    let colHex = store.lists.first(where: { $0.id == lid })?.color ?? "#8E6F3E"
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(hex: colHex))
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 6) {
                    Text(signboardTitleText)
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)

                    if store.basketFilter != .someday {
                        Text("已完成 \(doneCount) / \(totalCount)")
                            .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                            .foregroundStyle(doneCount > 0 ? palette.brand : palette.inkFaint)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(palette.trayBg, in: Capsule())
                    } else {
                        Text("共 \(totalCount) 项")
                            .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(palette.trayBg, in: Capsule())
                    }
                }

                Text(signboardSubtitleText)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if case .fruit(.lemon) = store.basketFilter, !store.overdueTriageQueue.isEmpty {
                OrchardButton("逐条处理", systemImage: "rectangle.stack", variant: .subtleTint, compact: true, palette: palette) {
                    store.isOverdueTriageOpen = true
                }
            } else if case .customList(let lid) = store.basketFilter,
                      let target = store.lists.first(where: { $0.id == lid && $0.kind == .custom }) {
                OrchardButton("编辑", systemImage: "slider.horizontal.3", variant: .secondaryPaper, compact: true, palette: palette) {
                    editingCustomList = target
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6.5)
        .background(palette.card.opacity(0.90), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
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
        VStack(spacing: 5) {
            FrostedBasketPocketBar(
                countsByFruit: store.selectedDayPendingByFruit,
                totalTaskCount: store.selectedDayTotalPendingCount,
                activeFilter: store.basketFilter,
                palette: palette,
                cardSize: cardSize,
                dragSession: dragSession,
                previewProvider: { fk in store.previewTasksByFruit[fk] ?? [] },
                onSelectFilter: { nextFilter, nx, ny in
                    store.basketFilter = nextFilter
                    store.triggerInkBloom(normX: nx, normY: ny, colorHex: palette.brandHex)
                }
            )
            .zIndex(12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    listChipButton(
                        isSelected: store.basketFilter == .inbox,
                        label: "收集箱",
                        count: store.inboxPendingCount,
                        isHollowSquare: true
                    ) {
                        store.basketFilter = .inbox
                    }

                    ForEach(store.lists.filter { $0.kind == .custom }) { custom in
                        let sel = (store.basketFilter == .customList(custom.id))
                        let customCol = Color(hex: custom.color)
                        Button {
                            HapticsEngine.tick()
                            store.basketFilter = .customList(custom.id)
                        } label: {
                            HStack(spacing: 3.5) {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(customCol)
                                    .frame(width: 9.5, height: 9.5)
                                Text(custom.shortName)
                                    .font(.system(size: 10.2, weight: sel ? .bold : .medium))
                                if let c = custom.pending_count, c > 0 {
                                    Text("\(c)")
                                        .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                                        .opacity(0.85)
                                }
                            }
                            .foregroundStyle(sel ? palette.ink : palette.inkSoft)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                sel ? customCol.opacity(palette.isDark ? 0.24 : 0.14) : palette.card.opacity(0.86),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(sel ? customCol : palette.line, lineWidth: sel ? 1.15 : 0.85)
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .orchardContextPopover(palette: palette) { dismiss in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(custom.name)
                                    .font(.system(size: 10.5, weight: .bold, design: .serif))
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
                        store.basketFilter = .someday
                    }

                    Button {
                        HapticsEngine.tick()
                        showNewCustomListPopover = true
                    } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "plus")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("新清单")
                                .font(.system(size: 9.8, weight: .semibold))
                        }
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(palette.brandSoft.opacity(0.65), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.brand.opacity(0.35), lineWidth: 0.85))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }
                .padding(.horizontal, 1)
            }
            .frame(height: 24)
        }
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
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(isSelected ? palette.cardRaised : palette.card.opacity(0.84), in: Capsule())
            .overlay(Capsule().strokeBorder(isSelected ? palette.inkSoft : palette.line, lineWidth: isSelected ? 1.1 : 0.85))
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
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入“下周三下午 3 点汇报”或点「＋」选择日期添加")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(store.upcomingDayGroups, id: \.ymd) { group in
                            let delta = TimeZoneHelper.diffDays(from: store.todayYMD, to: group.ymd)
                            let cnWeeks = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
                            let dow = TimeZoneHelper.weekday0Sun(forYMD: group.ymd)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("\(group.ymd) · \(cnWeeks[max(0, min(6, dow))])")
                                        .font(.system(size: 10.5, weight: .bold, design: .serif))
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
                                        store.selectDay(group.ymd)
                                        store.scheduleLens = .monthSplit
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
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("暂时不确定哪天做的事可以放进「待定」，不占今日列表也不会忘")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 5) {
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

    // MARK: - 紧凑态舞台 (`368 × 384 pt`)

    @ViewBuilder
    private func compactPrimaryStage(scrollProxy: ScrollViewProxy) -> some View {
        let hasAuxBanner = (store.isFocusLocked || store.isFocusZipperExpanded || !store.activeReminderAlerts.isEmpty)
        VStack(spacing: 6) {
            if store.calendarDisplayMode == .daylightTimeline {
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
                        ensureExpandedForTallModal()
                        store.isDailyPlanSheetOpen = true
                    },
                    onResizeTaskDuration: { task, nextMinutes in
                        store.resizeTaskDuration(task, minutes: nextMinutes)
                    },
                    onSwitchToCalendar: {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            store.calendarDisplayMode = .weekOrMonth
                        }
                    },
                    onSelectTask: { tapped in
                        focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                    }
                )
            } else if !hasAuxBanner {
                MiniWeekRibbonView(
                    weekDays: store.currentWeekDays,
                    selectedDayYMD: store.selectedDayYMD,
                    todayYMD: store.todayYMD,
                    timeZone: store.activeTimeZone,
                    summaries: store.monthSummaries,
                    palette: palette,
                    showBirthdayHighlight: shouldShowBirthdayFeatures,
                    dragSession: dragSession,
                    isFoldedMonthBanner: false,
                    onSwitchToTimeline: {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            store.calendarDisplayMode = .daylightTimeline
                        }
                    },
                    onSelectDay: { store.selectDay($0) },
                    onExpandMonth: {
                        store.primaryTab = .schedule
                        store.scheduleLens = .monthSplit
                        switchStage(to: .expanded)
                    }
                )
            }

            taskListScrollArea(items: store.filteredTasksForDisplay)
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
                        .font(.system(size: 10.5, weight: .bold, design: .serif))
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
                        .font(.system(size: 10, weight: .bold, design: .serif))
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
                            : (confirmBatchDelete ? palette.onBrand : palette.inkSoft)
                    )
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(confirmBatchDelete ? palette.brand : palette.trayBg, in: Capsule())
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
        let btnSide: CGFloat = isExpanded ? 23.5 : 21.5
        return HStack(spacing: isExpanded ? 4 : 3.5) {
            TearOffDayBadge(
                dayYMD: store.selectedDayYMD,
                isToday: store.selectedDayYMD == store.todayYMD,
                isBirthdaySpecialDay: shouldShowBirthdayFeatures && store.isSelectedDayRecipientBirthday,
                recipientName: store.birthdayProfile.recipientName,
                almanac: store.almanac,
                unlockedSealCount: store.unlockedSealCount,
                commemorativeText: headerCommemorativeLabel,
                palette: palette,
                onTapToday: { store.jumpToToday() },
                onTapSolarTerm: {
                    ensureExpandedForTallModal()
                    showSealCabinet = true
                },
                onReplayBirthdayGift: shouldShowBirthdayFeatures ? {
                    if effectiveStage != .expanded {
                        switchStage(to: .expanded)
                    }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                        store.replayBirthdayOpeningCeremony()
                    }
                } : nil,
                onOpenCommemorative: {
                    if shouldShowBirthdayFeatures {
                        showCommemorativePopover = true
                    } else {
                        ensureExpandedForTallModal()
                        store.isCountdownCabinetOpen = true
                    }
                },
                onInteractiveHoverChanged: { h in visibilityBox.updateInteractiveHover(h) }
            )
            .popover(isPresented: $showCommemorativePopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("✦ \(store.birthdayProfile.recipientName)的生日 · 12月26日")
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.brand)

                    OrchardButton(
                        "重温生日贺卡与许愿蜡烛",
                        systemImage: "gift.fill",
                        variant: .primaryVermilion,
                        compact: true,
                        palette: palette
                    ) {
                        showCommemorativePopover = false
                        if effectiveStage != .expanded {
                            switchStage(to: .expanded)
                        }
                        store.replayBirthdayOpeningCeremony()
                    }

                    OrchardButton(
                        "保存生日纪念卡片",
                        systemImage: "photo.artframe",
                        variant: .goldKeepsake,
                        compact: true,
                        palette: palette
                    ) {
                        showCommemorativePopover = false
                        ensureExpandedForTallModal()
                        posterForceBirthdayStyle = true
                        showDayPoster = true
                    }

                    OrchardHairline(palette: palette)

                    Button {
                        HapticsEngine.tick()
                        showCommemorativePopover = false
                        ensureExpandedForTallModal()
                        store.isCountdownCabinetOpen = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "hourglass")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("管理全部倒数日（\(store.countdowns.count)）")
                                .font(.system(size: 10.5, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(isCommemorativeCountdownHovered ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            isCommemorativeCountdownHovered ? palette.cardRaised : Color.clear,
                            in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isCommemorativeCountdownHovered = $0 }
                }
                .padding(12)
                .frame(width: 226, alignment: .leading)
                .orchardPopoverChrome(palette: palette)
            }

            Spacer(minLength: 2)

            if !store.overdueTriageQueue.isEmpty {
                Button {
                    HapticsEngine.snap()
                    if !isExpanded {
                        switchStage(to: .expanded)
                    }
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                        store.primaryTab = .lists
                        store.basketFilter = .fruit(.lemon)
                        store.isFruitAtelierActive = true
                    }
                } label: {
                    HStack(spacing: 2.5) {
                        FruitEmblemCanvas(kind: .lemon, size: 11.5, mode: .flat, solo: true, tiny: true, palette: palette)
                        Text("\(store.overdueTriageQueue.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.fruitCat(.lemon))
                    }
                    .padding(.horizontal, 5.5)
                    .frame(height: btnSide)
                    .background(palette.fruitTone(.lemon), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 0.9))
                }
                .buttonStyle(OrchardPressScaleStyle())
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help("有 \(store.overdueTriageQueue.count) 项逾期任务待处理 · 点击直达逾期整理")
            }

            Button {
                HapticsEngine.tick()
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                    if store.isFocusLocked {
                        store.isIncenseCurtainOpen.toggle()
                    } else {
                        store.isFocusZipperExpanded.toggle()
                    }
                }
            } label: {
                Image(systemName: store.isFocusLocked ? "flame.fill" : "flame")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(store.isFocusLocked ? palette.brand : palette.fruitCat(.bread))
            }
            .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: store.isFocusLocked, size: btnSide))
            .onHover { visibilityBox.updateInteractiveHover($0) }
            .help(store.isFocusLocked ? "专注进行中 · 点击切换沉浸专注画面" : "打开番茄专注计时栏（默认 \(store.focusDurationMinutes) 分钟）")

            Button {
                HapticsEngine.tick()
                showControlCenterPopover.toggle()
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(showControlCenterPopover ? palette.brand : palette.inkSoft)

                    if store.storageMode == .online || store.syncErrorBanner != nil || store.failedOutboxCount > 0 {
                        Circle()
                            .fill(
                                store.syncErrorBanner != nil || store.failedOutboxCount > 0
                                    ? palette.fruitFill(.lemon)
                                    : palette.statusJade
                            )
                            .frame(width: 5, height: 5)
                            .offset(x: 3.5, y: -2.5)
                    }
                }
            }
            .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: showControlCenterPopover, size: btnSide))
            .onHover { visibilityBox.updateInteractiveHover($0) }
            .help("快捷控制匣：实时外观主题、桌面模式、日课工具与偏好设置（⌘,）")
            .popover(isPresented: $showControlCenterPopover, arrowEdge: .bottom) {
                OrchardControlCenterPopover(
                    store: store,
                    palette: palette,
                    isMenuBarPopover: isMenuBarPopover,
                    shouldShowBirthdayFeatures: shouldShowBirthdayFeatures,
                    onDismiss: { showControlCenterPopover = false },
                    onOpenEveningReview: {
                        ensureExpandedForTallModal()
                        store.isDailyReviewSheetOpen = true
                    },
                    onOpenDayPoster: {
                        ensureExpandedForTallModal()
                        posterForceBirthdayStyle = false
                        showDayPoster = true
                    },
                    onOpenCountdownCabinet: {
                        ensureExpandedForTallModal()
                        store.isCountdownCabinetOpen = true
                    },
                    onOpenSealCabinet: {
                        ensureExpandedForTallModal()
                        showSealCabinet = true
                    },
                    onOpenSmartPlanner: {
                        ensureExpandedForTallModal()
                        store.isDailyPlanSheetOpen = true
                    },
                    onCreateNewCustomList: {
                        if effectiveStage != .expanded {
                            switchStage(to: .expanded)
                        }
                        store.primaryTab = .lists
                        showNewCustomListPopover = true
                    },
                    onOpenTrash: {
                        ensureExpandedForTallModal()
                        store.isTrashSheetOpen = true
                    },
                    onOpenSettings: { openSettingsStudio() }
                )
            }

            if !isMenuBarPopover {
                Button {
                    HapticsEngine.tick()
                    store.pinMode = (store.pinMode == .desktopWallpaper) ? .floatingTop : .desktopWallpaper
                } label: {
                    Image(systemName: store.pinMode == .floatingTop ? "pin.fill" : "pin.slash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(store.pinMode == .floatingTop ? palette.brand : palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: store.pinMode == .floatingTop, size: btnSide))
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help(store.pinMode == .floatingTop ? "当前：全局置顶（点击切为钉在壁纸层）" : "当前：钉在壁纸层（点击切为全局置顶）")
            } else {
                Button {
                    HapticsEngine.tick()
                    if store.isDesktopStickerHidden {
                        store.showDesktopSticker()
                        onRequestClosePopover?()
                    } else {
                        store.hideDesktopSticker()
                    }
                } label: {
                    Image(systemName: store.isDesktopStickerHidden ? "macwindow.badge.plus" : "eye.slash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(store.isDesktopStickerHidden ? palette.brand : palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: store.isDesktopStickerHidden, size: btnSide))
                .help(store.isDesktopStickerHidden ? "放回桌面常驻" : "隐藏桌面面板")
            }

            Button {
                HapticsEngine.snap()
                switchStage(to: isExpanded ? .compact : .expanded)
            } label: {
                Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
            }
            .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: false, size: btnSide))
            .onHover { visibilityBox.updateInteractiveHover($0) }
            .help(isExpanded ? "收起为小窗（⌘E）" : "展开完整视图（⌘E）")
        }
    }

    @ViewBuilder
    private func keyboardShortcutsLayer(isExpanded: Bool) -> some View {
        Group {
            Button("") {
                guard !store.isBirthdayCeremonyPresented else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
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

            if store.isBirthdayCeremonyPresented || store.activeSealCeremonyTitle != nil || store.isCommandPaletteOpen || store.isOverdueTriageOpen || store.isIncenseCurtainOpen || isBatchSelecting {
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
                        } else if store.isIncenseCurtainOpen {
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
                    FruitEmblemCanvas(kind: .lemon, size: 24, mode: .flat, solo: true, palette: palette)
                    Text("太棒了，当前没有逾期任务")
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("所有待办都在计划节奏内，保持这份从容")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            case .fruit(let fk):
                VStack(spacing: 6) {
                    FruitEmblemCanvas(kind: fk, size: 24, mode: .flat, solo: true, palette: palette)
                    Text("今日暂无「\(fk.roleTag)」待办")
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入即可直接添加到「\(fk.roleTag)」")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            case .inbox:
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                    Text("收集箱很清爽")
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("随手记下的未分类待办会暂存在这里")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            case .customList(let lid):
                let lst = store.lists.first(where: { $0.id == lid })
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(hex: lst?.color ?? "#8E6F3E"))
                        .frame(width: 20, height: 20)
                    Text("「\(lst?.shortName ?? "此清单")」暂无今日待办")
                        .font(.system(size: 11.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("在下方输入或点「＋」即可添加到此清单")
                        .font(.system(size: 10, weight: .medium))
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
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ForEach(FruitKind.allCases) { fk in
                    FruitEmblemCanvas(kind: fk, size: 18, mode: .flat, solo: true, palette: palette)
                }
            }
            .opacity(0.88)
            Text(store.selectedDayYMD == store.todayYMD ? "今天暂无待办 · 在下方输入或点「＋」添加" : "这一天暂无安排 · 在下方输入即可添加到当天")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.inkFaint)
        }
    }

    private func taskListScrollArea(items: [TaskItem]) -> some View {
        let visibleDoneCount = items.filter { $0.status == .done }.count
        return Group {
            if items.isEmpty && store.foldedCompletedCountForSelectedDay == 0 {
                contextualEmptyListCard
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 12)
                    .background(palette.card.opacity(0.48), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4.5) {
                        if isBatchSelecting {
                            batchActionBar(visibleItems: items)
                        }

                        ForEach(items) { item in
                            buildTaskRow(for: item)
                                .id(item.id)
                        }

                        if store.foldedCompletedCountForSelectedDay > 0 {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(palette.inkSoft)
                                    .frame(width: 14, height: 14)
                                    .background(palette.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(palette.lineStrong, lineWidth: 0.8))
                                Text("已收起 \(store.foldedCompletedCountForSelectedDay) 项已完成任务")
                                    .font(.system(size: 10.2, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                Spacer()
                                Button(store.isShowingFoldedCompleted ? "收起" : "展开查看") {
                                    HapticsEngine.tick()
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        store.toggleShowFoldedCompleted()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.brand)

                                Button("全部显示") {
                                    HapticsEngine.tick()
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        store.restoreFoldedCompletedForSelectedDay()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(palette.trayBg.opacity(0.78), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        } else if visibleDoneCount > 0 {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(palette.inkSoft)
                                    .frame(width: 14, height: 14)
                                    .background(palette.card, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(palette.lineStrong, lineWidth: 0.8))
                                Text("已完成 \(visibleDoneCount) 项")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                Spacer()
                                Button("收起已完成") {
                                    HapticsEngine.tick()
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        store.sweepCompletedTodayWithEraser()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.inkSoft)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(palette.trayBg.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        }
                    }
                    .padding(.top, 1)
                    .padding(.bottom, 6)
                }
            }
        }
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
                store.moveTaskToSomeday(item)
            },
            onSaveDetailedEdit: { sub in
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
            },
            onToggleComplete: { t, sx, sy in
                store.toggleComplete(t, sourceNormX: sx, sourceNormY: sy)
            },
            onToggleExpandSubtasks: {
                if store.expandedSubtaskParentIDs.contains(item.id) {
                    store.expandedSubtaskParentIDs.remove(item.id)
                } else {
                    store.expandedSubtaskParentIDs.insert(item.id)
                }
                store.reloadAllFromActiveRepo(forceAteliers: false)
            },
            onAddSubtask: { subTitle in
                _ = store.createTask(draft: TaskDraft(
                    title: subTitle,
                    list_id: item.list_id,
                    parent_id: item.id
                ))
            },
            onReschedule: { offset in
                store.rescheduleTask(item, dayOffsetFromToday: offset)
            },
            onMoveList: { lid in
                // 严守 `AGENTS.md`：移到原清单是空操作、不断延续链
                guard item.list_id != lid else { return }
                store.updateTask(item, listID: .some(lid))
            },
            onSaveEdit: { nextTitle, nextNotes, nextPrio, nextListID in
                store.updateTask(item, title: nextTitle, notes: nextNotes, listID: .some(nextListID), priority: nextPrio)
            },
            onFocusTask: {
                store.toggleFocusZipper(locked: true, taskTitle: item.title, taskID: rid)
                store.isIncenseCurtainOpen = true
            },
            onEraseDelete: {
                store.deleteTaskWithEraser(item)
            }
        )
    }

    private func openSettingsStudio() {
        ensureExpandedForTallModal()
        showSettings = true
    }

    private func switchStage(to next: WorkspaceCoordinator.CardStage) {
        let anim: Animation? = reduceMotion ? nil : .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22)
        withAnimation(anim) {
            if isMenuBarPopover {
                store.popoverStage = (next == .edgeRibbon || next == .focusPill) ? .compact : next
            } else {
                store.desktopStage = next
            }
        }
        onRequestStageResize?(next)
    }
}
