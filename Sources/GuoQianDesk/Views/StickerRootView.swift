import AppKit
import GuoQianDeskCore
import SwiftUI

/// 单卡四阶弹簧折笺主界面（桌面悬浮贴纸与顶部菜单栏弹窗同源渲染、各自持有独立折笺阶段）：
/// - Stage 0 `edgeRibbon`：贴边 `26 × 192 pt` 宣纸竹签呼吸条（搭载高斯距离核 Dock 波浪连续放大 `14pt -> 26pt`，单击某果直达对应果篮）；
/// - Stage 1 `compact`：紧凑日签贴纸 `368 × 364 pt`（晴窗竹影 + 节气微粒 + 手撕台历 + 今日竹签 + 周历/十二时辰轴 + 待办流 + 速记）；
/// - Stage 2 `expanded`：展卷全览笺 `404 × 736 pt`（对角多米诺波浪月历 + 3D 全息磨砂果袋 + 宋式焚香专注幕 + 3D 清酸叠卡 + 软胶橡皮擦收纳）；
/// - Stage 3 `focusPill`：迷你燃香灵动浮囊 `186 × 38 pt`（横卧实时燃短檀香丝 + 呼吸火星点）。
public struct StickerRootView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public var isMenuBarPopover: Bool = false
    @ObservedObject private var visibilityBox: SurfaceVisibilityBox
    public var onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)?
    public var onRequestDockEdge: (() -> Void)?
    public var onRequestClosePopover: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var showSettings: Bool = false
    @ViewState private var showSealCabinet: Bool = false
    @ViewState private var showDayPoster: Bool = false
    @ViewState private var highlightedTaskID: Int? = nil
    @ViewState private var dragSession = StickerDragSession()
    @ViewState private var cardSize: CGSize = CGSize(width: 368, height: 364)
    @ViewState private var ribbonHoverY: CGFloat? = nil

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

    public var body: some View {
        attachSmartSheets(to: stageSwitchContent)
            .onReceive(NotificationCenter.default.publisher(for: .gqPresentSurfaceSheet)) { note in
                guard visibilityBox.ownsGlobalSheets,
                      let raw = note.object as? String,
                      let req = SurfaceSheetRequest(rawValue: raw) else { return }
                switch req {
                case .settings:
                    showSettings = true
                case .sealCabinet:
                    showSealCabinet = true
                case .dayPoster:
                    showDayPoster = true
                }
            }
    }

    @ViewBuilder
    private var stageSwitchContent: some View {
        ZStack {
            switch effectiveStage {
            case .edgeRibbon:
                edgeBreathingRibbonBody
            case .focusPill:
                FocusIncensePillStageView(
                    remainingSeconds: store.focusRemainingSeconds,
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
            StorageSettingsSheet(store: store, palette: palette) {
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
                palette: palette,
                onOpenEveningReview: {
                    store.isDailyReviewSheetOpen = true
                }
            ) {
                showDayPoster = false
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
                        onOpenPoster: { showDayPoster = true }
                    ) {
                        store.isDailyReviewSheetOpen = false
                    }
                    .onAppear { NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil) }
                    .onDisappear { NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil) }
                }
        } else {
            content
        }
    }

    // MARK: - Stage 0: 屏幕边缘 26pt 宣纸竹签呼吸条（搭载高斯距离核 Dock 波浪连续放大 14pt -> 26pt）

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
                isSurfaceVisible: visibilityBox.isSurfaceVisible
            )

            VStack(spacing: 6) {
                Circle()
                    .fill(store.isFocusLocked ? Color(hex: "#CFDC5A") : palette.brand)
                    .frame(width: 6, height: 6)

                ForEach(Array(fruits.enumerated()), id: \.element.id) { idx, fk in
                    let approxSlotY: CGFloat = 34 + CGFloat(idx) * 25
                    let magSize = reduceMotion ? 14.0 : Self.gaussianDockFruitSize(hoverY: ribbonHoverY, slotCenterY: approxSlotY)
                    Button {
                        HapticsEngine.snap()
                        store.basketFilter = .fruit(fk)
                        switchStage(to: .expanded)
                    } label: {
                        FruitEmblemCanvas(kind: fk, size: magSize, mode: .flat, solo: true, tiny: magSize < 19, palette: palette)
                            .frame(width: 24, height: 23)
                    }
                    .buttonStyle(.plain)
                    .help("直达「\(fk.label)」果篮（待办 \(store.selectedDayPendingByFruit[fk] ?? 0) 项）")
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
        .contextMenu {
            Button("展开为紧凑贴纸") { switchStage(to: .compact) }
            Button("展卷为全览果笺") { switchStage(to: .expanded) }
            Divider()
            Button("隐藏桌面贴纸至顶部菜单栏") { store.hideDesktopSticker() }
        }
        .help("果签贴边呼吸签 · 滑过波浪放大果子，单击展开，上下拖动可沿屏幕边移动，右键可隐藏至菜单栏")
    }

    // MARK: - Stage 1 & Stage 2: 紧凑贴纸 ↔ 展卷全览笺

    private var mainCardBody: some View {
        let isExpanded = (effectiveStage == .expanded)
        let displayedItems = store.filteredTasksForDisplay
        let visibleDoneCount = displayedItems.filter { $0.status == .done }.count

        return ScrollViewReader { scrollProxy in
            ZStack {
                // Layer 1 & 2：宣纸琉璃基底 + 晴窗斜阳竹叶虚影 + 二十四节气微粒 + 亚表面追光金晕
                XuanGlassCardSurface(
                    palette: palette,
                    themeStyle: store.themeStyle,
                    paperOpacity: store.paperOpacity,
                    cornerRadius: OrchardRadius.l,
                    trackHoverRim: true,
                    visualIntensity: store.ambientVisualIntensity,
                    particleKind: store.currentAtmosphericParticle,
                    timeZone: store.activeTimeZone,
                    isSurfaceVisible: visibilityBox.isSurfaceVisible
                )

                // Layer 3：「生宣入水」18 瓣极坐标水彩/朱砂洇染波纹
                InkBloomCanvasOverlay(bursts: store.inkBlooms)

                // Layer 4：核心交互舞台
                VStack(spacing: isExpanded ? 8 : 7) {
                    // 1. 页头：手撕台历（点节气章开藏印匣）+ 清酸柠檬签 + 单机/联机灵动豆 + 图钉/贴边/展卷/设置
                    headerToolbar(isExpanded: isExpanded)

                    // 2. 今日立体竹签进度串（点果子定位任务，点右侧 X/Y 计数一键生成 2x 宣纸日课海报，实时回写空槽坐标）
                    ProgressSkewerView(
                        tasks: store.todayTasks,
                        arrivingKeys: store.arrivingKeys,
                        palette: palette,
                        maxVisible: isExpanded ? 9 : 7,
                        orbSize: isExpanded ? 23 : 21,
                        cardSize: cardSize,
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
                            showDayPoster = true
                        },
                        onReportNextTailSlotNorm: { nx, ny in
                            store.updateNextSkewerTailSlotNorm(x: nx, y: ny)
                        },
                        onInteractiveHoverChanged: { h in
                            visibilityBox.updateInteractiveHover(h)
                        }
                    )

                    // 2b. 到点提醒卡内联提示带（与右上角悬浮宣纸提醒签同步联动）
                    if let dueAlert = store.activeReminderAlerts.first {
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
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.brand, in: Capsule())

                            Button("+10m") {
                                HapticsEngine.tick()
                                store.snoozeReminder(dueAlert, minutes: 10)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(palette.brandSoft, in: Capsule())

                            Button {
                                store.dismissReminderAlert(taskID: dueAlert.realTaskID)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(palette.inkFaint)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.brandSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.s)
                                .strokeBorder(palette.brand.opacity(0.48), lineWidth: 1)
                        )
                    }

                    // 2c. 「吉日倒数签」置顶折角签牌带（无置顶项时 0pt 自动折叠）
                    CountdownPinnedRibbonView(
                        pinnedItems: store.pinnedCountdowns,
                        todayYMD: store.todayYMD,
                        palette: palette,
                        onOpenCabinet: {
                            store.isCountdownCabinetOpen = true
                        }
                    )

                    // 3. 渐进空间归还（1.A）：仅在专注计时中或用户点开「专注」入口时展开全宽黄铜拉链舱，空闲态把 38pt 空间还给任务与时辰轴
                    if store.isFocusLocked || (isExpanded && store.isFocusZipperExpanded) {
                        ZipperFocusCapsule(
                            isLocked: store.isFocusLocked,
                            remainingSeconds: store.focusRemainingSeconds,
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

                    // 4. 日历 / 十二时辰光轴切换舞台（展卷态支持一键折叠 6×7 月历为单行周历，给四象限或长列表腾出充足空间）
                    if store.calendarDisplayMode == .daylightTimeline {
                        DaylightTimelineView(
                            dayYMD: store.selectedDayYMD,
                            isToday: store.selectedDayYMD == store.todayYMD,
                            isExpanded: isExpanded,
                            tasks: store.selectedDayTasks,
                            icsEvents: store.selectedDayIcsEvents,
                            timeZone: store.activeTimeZone,
                            palette: palette,
                            dragSession: dragSession,
                            onOpenSmartPlan: {
                                store.isDailyPlanSheetOpen = true
                            },
                            onResizeTaskDuration: { task, nextMinutes in
                                store.resizeTaskDuration(task, minutes: nextMinutes)
                            },
                            onSwitchToCalendar: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                    store.calendarDisplayMode = .weekOrMonth
                                }
                            },
                            onSelectTask: { tapped in
                                focusAndHighlightTask(tapped, scrollProxy: scrollProxy)
                            }
                        )
                    } else if isExpanded && !store.isExpandedCalendarCollapsed {
                        MonthCalendarFolioView(
                            year: store.viewingYear,
                            month: store.viewingMonth,
                            gridDays: store.monthGridDays,
                            selectedDayYMD: store.selectedDayYMD,
                            todayYMD: store.todayYMD,
                            summaries: store.monthSummaries,
                            icsEventsByDay: store.monthIcsEventsByDay,
                            palette: palette,
                            dragSession: dragSession,
                            onSwitchToTimeline: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                    store.calendarDisplayMode = .daylightTimeline
                                }
                            },
                            onSelectDay: { store.selectDay($0) },
                            onShiftMonth: { store.shiftMonth(by: $0) },
                            onJumpToday: { store.jumpToToday() },
                            onCollapse: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                    store.isExpandedCalendarCollapsed = true
                                }
                            }
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                    } else {
                        MiniWeekRibbonView(
                            weekDays: store.currentWeekDays,
                            selectedDayYMD: store.selectedDayYMD,
                            todayYMD: store.todayYMD,
                            timeZone: store.activeTimeZone,
                            summaries: store.monthSummaries,
                            palette: palette,
                            dragSession: dragSession,
                            isFoldedMonthBanner: isExpanded,
                            onSwitchToTimeline: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                    store.calendarDisplayMode = .daylightTimeline
                                }
                            },
                            onSelectDay: { store.selectDay($0) },
                            onExpandMonth: {
                                if isExpanded {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.84)) {
                                        store.isExpandedCalendarCollapsed = false
                                    }
                                } else {
                                    switchStage(to: .expanded)
                                }
                            }
                        )
                    }

                    // 5. 展卷态专属：液态游标 + 3D 全息探卡磨砂宣纸果袋栏 + 四象限/专注/吉日/朝夕/昼夜切换快捷带
                    if isExpanded {
                        FrostedBasketPocketBar(
                            countsByFruit: store.selectedDayPendingByFruit,
                            totalTaskCount: store.selectedDayTotalPendingCount,
                            activeFilter: store.basketFilter,
                            palette: palette,
                            cardSize: cardSize,
                            dragSession: dragSession,
                            previewProvider: { store.previewTasks(for: $0, limit: 3) },
                            onSelectFilter: { nextFilter, nx, ny in
                                store.basketFilter = nextFilter
                                let colorHex: String
                                switch nextFilter {
                                case .fruit(let fk): colorHex = fk.defaultColorHex
                                default: colorHex = "#C23A2E"
                                }
                                store.triggerInkBloom(normX: nx, normY: ny, colorHex: colorHex)
                            }
                        )

                        expandedSmartToolbarRow
                    }

                    // 6. 四果专属微工坊 ↔ 四果待办任务串列表 ↔ 科学四象限（重要 × 紧急）2×2 宣纸宫格
                    if isExpanded && store.taskListDisplayMode == .quadrantMatrix {
                        EisenhowerMatrixView(
                            tasks: displayedItems,
                            subtasksByParent: store.subtasksByParent,
                            lists: store.lists,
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
                            }
                        )
                    } else if isExpanded, case .fruit(let activeFruit) = store.basketFilter, store.isFruitAtelierActive {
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
                    } else {
                        taskListScrollArea(items: displayedItems)
                    }

                    // 7. 展卷态且列表内有可见已完成项时：紧凑宣纸软胶橡皮擦一键无损收纳滑轨
                    if isExpanded && visibleDoneCount > 0 {
                        EraserDeletePill(
                            label: "滑动橡皮擦 · 收纳本页 \(visibleDoneCount) 项已完成",
                            doneLabel: "已收纳折叠",
                            palette: palette,
                            height: 26,
                            onErased: {
                                store.sweepCompletedTodayWithEraser()
                            }
                        )
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    // 8. 底部水彩荧光笔实时分词一句话速记框（含翻页灵感、灵犀批量生签与回车化烟上浮）
                    QuickCaptureBarView(
                        lists: store.lists,
                        tags: store.tags,
                        timeZone: store.activeTimeZone,
                        palette: palette,
                        onOpenPalette: {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                store.isCommandPaletteOpen = true
                            }
                        },
                        onOpenAiComposer: { seed in
                            store.aiComposerSeedText = seed
                            store.isAiComposerOpen = true
                        },
                        onSubmitText: { raw in
                            store.quickAdd(rawInput: raw)
                            store.triggerInkBloom(normX: 0.45, normY: 0.92, colorHex: "#C23A2E")
                        }
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)

                // Layer 5：前景高光特效、物理钟摆拖拽浮卡、宋式焚香流体幕、3D 清酸台、「寻签令」与昼夜圆幕
                if let flight = store.activeFlight {
                    FlyingFruitArcOverlay(event: flight, palette: palette)
                }

                if store.celebrationSealVisible {
                    TodayClearedSealOverlay(palette: palette)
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

                // 「宋式焚香」26 节点可破风拨烟流体专注幕
                if store.isFocusLocked && store.isIncenseCurtainOpen {
                    IncenseZenCurtainView(
                        remainingSeconds: store.focusRemainingSeconds,
                        durationMinutes: store.isFocusLocked ? store.activeFocusSessionMinutes : store.focusDurationMinutes,
                        boundTaskTitle: store.focusBoundTaskTitle,
                        palette: palette,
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

                // 3D 景深扑克甩卡「清酸台」弹层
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

                // 「寻签令」双栖搜签与命令面板（带左侧竹签朱砂游珠）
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
                            onOpenSealCabinet: { showSealCabinet = true },
                            onOpenDayPoster: { showDayPoster = true },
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
                    .padding(.bottom, 48)
                }

                // 昼夜圆形扩散切场帷幕
                CircularThemeRevealOverlay(
                    reveal: store.activeThemeReveal,
                    currentPalette: palette,
                    cornerRadius: OrchardRadius.l
                )
            }
            .coordinateSpace(name: "StickerCardSpace")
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
            // 隐藏快捷键触发器：⌘K 寻签令，⌘E 切换折笺展卷，⌘, 打开设置舱
            .background(
                Group {
                    Button("") {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                            store.isCommandPaletteOpen.toggle()
                        }
                    }
                    .keyboardShortcut("k", modifiers: .command)
                    .opacity(0)

                    Button("") {
                        switchStage(to: isExpanded ? .compact : .expanded)
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    .opacity(0)

                    Button("") {
                        showSettings = true
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    .opacity(0)

                    if store.activeSealCeremonyTitle != nil || store.isCommandPaletteOpen || store.isOverdueTriageOpen || store.isIncenseCurtainOpen {
                        Button("") {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                                if store.activeSealCeremonyTitle != nil {
                                    store.dismissSealCeremony()
                                } else if store.isCommandPaletteOpen {
                                    store.isCommandPaletteOpen = false
                                } else if store.isOverdueTriageOpen {
                                    store.isOverdueTriageOpen = false
                                } else if store.isIncenseCurtainOpen {
                                    store.isIncenseCurtainOpen = false
                                }
                            }
                        }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                    }
                }
                .frame(width: 0, height: 0)
            )
            .clipped()
        }
    }

    private func focusAndHighlightTask(_ tapped: TaskItem, scrollProxy: ScrollViewProxy) {
        HapticsEngine.tick()
        if let ymd = TimeZoneHelper.ymd(of: tapped.effectiveISO, in: store.activeTimeZone) {
            if store.selectedDayYMD != ymd {
                store.selectDay(ymd)
            }
        } else if store.selectedDayYMD != store.todayYMD {
            store.jumpToToday()
        }
        if store.basketFilter != .all {
            store.basketFilter = .all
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

    // MARK: - 子区块构建

    private var expandedSmartToolbarRow: some View {
        HStack(spacing: 4.5) {
            // 工坊 ↔ 列表 ↔ 四象限切换胶囊（选中四果袋时动态浮现对应果子的专属微工坊页签，支持拖拽悬停 380ms 自动翻开）
            HStack(spacing: 2) {
                if case .fruit(let activeFruit) = store.basketFilter {
                    let atelierOn = (store.taskListDisplayMode == .stream && store.isFruitAtelierActive)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            store.taskListDisplayMode = .stream
                            store.isFruitAtelierActive = true
                        }
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(FourFruitAtelierContainerView.atelierBadgeTitle(for: activeFruit))
                                .font(.system(size: 9.5, weight: atelierOn ? .bold : .medium))
                        }
                        .foregroundStyle(atelierOn ? palette.onBrand : palette.fruitCat(activeFruit))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(atelierOn ? palette.brand : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                ForEach(WorkspaceCoordinator.TaskListDisplayMode.allCases, id: \.rawValue) { mode in
                    let isFruitSelected: Bool = {
                        if case .fruit = store.basketFilter { return true }
                        return false
                    }()
                    let active = (store.taskListDisplayMode == mode) && !(mode == .stream && isFruitSelected && store.isFruitAtelierActive)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                            store.taskListDisplayMode = mode
                            if mode == .stream && isFruitSelected {
                                store.isFruitAtelierActive = false
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: mode == .quadrantMatrix ? "square.grid.2x2" : "list.bullet")
                                .font(.system(size: 9, weight: .semibold))
                            Text(mode.label)
                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                        }
                        .foregroundStyle(active ? palette.onBrand : palette.inkSoft)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(active ? palette.brand : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .background(
                        GeometryReader { tabGeo in
                            Color.clear
                                .onAppear {
                                    dragSession.registerSpringTrigger(
                                        id: "listmode-\(mode.rawValue)",
                                        frame: tabGeo.frame(in: .named("StickerCardSpace"))
                                    ) {
                                        if store.taskListDisplayMode != mode {
                                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                                store.taskListDisplayMode = mode
                                                if mode == .stream && isFruitSelected {
                                                    store.isFruitAtelierActive = false
                                                }
                                            }
                                        }
                                    }
                                }
                                .onChange(of: tabGeo.frame(in: .named("StickerCardSpace"))) { _, nextF in
                                    dragSession.registerSpringTrigger(
                                        id: "listmode-\(mode.rawValue)",
                                        frame: nextF
                                    ) {
                                        if store.taskListDisplayMode != mode {
                                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                                store.taskListDisplayMode = mode
                                                if mode == .stream && isFruitSelected {
                                                    store.isFruitAtelierActive = false
                                                }
                                            }
                                        }
                                    }
                                }
                                .onDisappear {
                                    dragSession.unregisterSpringTrigger(id: "listmode-\(mode.rawValue)")
                                }
                        }
                    )
                }
            }
            .padding(2)
            .background(palette.card.opacity(0.84), in: Capsule())
            .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))

            Spacer(minLength: 2)

            // 未开启专注时在此提供轻量「专注」入口（点击平滑展开黄铜封签拉链舱，避免空闲态常驻全宽大红条）
            if !store.isFocusLocked && !store.isFocusZipperExpanded {
                Button {
                    HapticsEngine.tick()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                        store.isFocusZipperExpanded = true
                    }
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "flame")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.fruitCat(.bread))
                        Text("专注")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 3)
                    .background(palette.card.opacity(0.84), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .help("展开黄铜封签番茄专注舱（\(store.focusDurationMinutes) 分钟）")
            }

            Button {
                HapticsEngine.tick()
                store.isCountdownCabinetOpen = true
            } label: {
                HStack(spacing: 2.5) {
                    Image(systemName: "hourglass")
                        .font(.system(size: 9, weight: .semibold))
                    Text(store.countdowns.isEmpty ? "吉日" : "吉日·\(store.countdowns.count)")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(palette.inkSoft)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(palette.card.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
            }
            .buttonStyle(.plain)
            .help("吉日倒数签与纪念日管理匣")

            // 仅在非「十二时辰光轴」态显示 [朝排]，根绝与时辰轴顶栏同屏重复双按钮
            if store.calendarDisplayMode != .daylightTimeline {
                Button {
                    HapticsEngine.tick()
                    store.isDailyPlanSheetOpen = true
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "sun.horizon")
                            .font(.system(size: 9, weight: .semibold))
                        Text("朝排")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 3)
                    .background(palette.card.opacity(0.84), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .help("朝理辰光：智能将待办排入今日空闲时间盒")
            }

            Button {
                HapticsEngine.tick()
                store.isDailyReviewSheetOpen = true
            } label: {
                HStack(spacing: 2.5) {
                    Image(systemName: "moon.stars")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.brand)
                    Text("夕拾")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 3)
                .background(palette.card.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
            }
            .buttonStyle(.plain)
            .help("夕拾复盘笺：日结收果、未完一键顺延明日与三言手札")

            // 卡片表面一键昼/夜/窗主题切场钮（无模态遮挡完整呈现圆形切场帷幕！）
            Button {
                HapticsEngine.snap()
                store.cycleThemeWithCurtain(originNormX: 0.93, originNormY: 0.54)
            } label: {
                let themeIcon: String = {
                    switch store.themeStyle {
                    case .solarPaper: return "sun.max.fill"
                    case .emberNight: return "flame.fill"
                    case .morningGlass: return "sparkles"
                    }
                }()
                Image(systemName: themeIcon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(store.themeStyle == .emberNight ? palette.brand : palette.inkSoft)
                    .frame(width: 22, height: 21)
                    .background(palette.card.opacity(0.84), in: Circle())
                    .overlay(Circle().strokeBorder(palette.line, lineWidth: 0.9))
            }
            .buttonStyle(.plain)
            .help("切换主题氛围（当前：\(store.themeStyle.title)，点击轮换昼·宣纸 / 夜·炉火 / 窗·琉璃）")
        }
    }

    private func headerToolbar(isExpanded: Bool) -> some View {
        let btnSide: CGFloat = isExpanded ? 23.5 : 21.5
        return HStack(spacing: isExpanded ? 4 : 3) {
            TearOffDayBadge(
                dayYMD: store.selectedDayYMD,
                isToday: store.selectedDayYMD == store.todayYMD,
                almanac: store.almanac,
                unlockedSealCount: store.unlockedSealCount,
                palette: palette,
                onTapToday: { store.jumpToToday() },
                onTapSolarTerm: { showSealCabinet = true },
                onInteractiveHoverChanged: { h in visibilityBox.updateInteractiveHover(h) }
            )

            Spacer(minLength: 2)

            // 存在非循环积压逾期任务时浮现「清酸 · N」柠檬徽标（点击掀开 3D 扑克叠卡清酸台）
            if !store.overdueTriageQueue.isEmpty {
                Button {
                    HapticsEngine.snap()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                        store.isOverdueTriageOpen.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        FruitEmblemCanvas(kind: .lemon, size: 12, mode: .flat, solo: true, tiny: true, palette: palette)
                        Text("清酸·\(store.overdueTriageQueue.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.fruitCat(.lemon))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, isExpanded ? 6 : 5)
                    .frame(height: btnSide)
                    .background(palette.fruitTone(.lemon), in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help("掀开 3D 景深扑克「清酸台」，左右甩卡或按方向键极速分拣 \(store.overdueTriageQueue.count) 颗逾期柠檬")
            }

            // 单机 / 联机同步状态与设置合一胶囊（合并重复的齿轮按钮，释放顶栏热区空间）
            Button {
                HapticsEngine.tick()
                showSettings = true
            } label: {
                HStack(spacing: 3.5) {
                    Circle()
                        .fill(
                            store.syncErrorBanner != nil || store.failedOutboxCount > 0
                                ? palette.fruitFill(.lemon)
                                : (store.storageMode == .online ? Color(hex: "#36B37E") : palette.stickCore)
                        )
                        .frame(width: 6, height: 6)
                    Text(store.storageMode == .online ? (store.isSyncing ? "同步…" : "联机") : "单机")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if store.failedOutboxCount > 0 {
                        Text("!\(store.failedOutboxCount)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.brand)
                    } else if store.pendingOutboxCount > 0 {
                        Text("↑\(store.pendingOutboxCount)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.brand)
                    }
                    Image(systemName: "gearshape")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.inkFaint)
                }
                .padding(.horizontal, isExpanded ? 6.5 : 5.5)
                .frame(height: btnSide)
                .background(palette.card.opacity(0.84), in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .onHover { visibilityBox.updateInteractiveHover($0) }
            .help(
                store.syncErrorBanner
                    ?? (store.storageMode == .online
                        ? "\(store.lastSyncText)（点击打开存储、同步与外观设置 ⌘,）"
                        : "单机本地存储模式（点击打开存储、联机与外观设置 ⌘,）")
            )

            if !isMenuBarPopover {
                Button {
                    HapticsEngine.tick()
                    store.pinMode = (store.pinMode == .desktopWallpaper) ? .floatingTop : .desktopWallpaper
                } label: {
                    Image(systemName: store.pinMode == .floatingTop ? "pin.fill" : "pin.slash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(store.pinMode == .floatingTop ? palette.brand : palette.inkSoft)
                        .frame(width: btnSide, height: btnSide)
                        .background(palette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help(store.pinMode == .floatingTop ? "当前：全局悬浮置顶（点击切为钉在桌面壁纸层不挡窗口）" : "当前：钉在桌面壁纸层（点击切为全局悬浮置顶）")

                Button {
                    HapticsEngine.snap()
                    onRequestDockEdge?()
                    switchStage(to: .edgeRibbon)
                } label: {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: btnSide, height: btnSide)
                        .background(palette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help("磁吸贴边收合为 26pt 竹签呼吸条（滑过波浪放大）")

                Button {
                    HapticsEngine.tick()
                    store.hideDesktopSticker()
                } label: {
                    Image(systemName: "eye.slash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: btnSide, height: btnSide)
                        .background(palette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .onHover { visibilityBox.updateInteractiveHover($0) }
                .help("隐藏桌面贴纸至顶部菜单栏（⌘H / ⌃⌥G 随时唤回）")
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
                    HStack(spacing: 3) {
                        Image(systemName: store.isDesktopStickerHidden ? "macwindow.badge.plus" : "eye.slash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(store.isDesktopStickerHidden ? "放回桌面" : "隐藏桌面")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(store.isDesktopStickerHidden ? palette.brand : palette.inkSoft)
                    .padding(.horizontal, 6)
                    .frame(height: btnSide)
                    .background(
                        store.isDesktopStickerHidden ? palette.brandSoft.opacity(0.88) : palette.card.opacity(0.78),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            store.isDesktopStickerHidden ? palette.brand.opacity(0.45) : palette.line,
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
                .help(store.isDesktopStickerHidden ? "将果签重新放回桌面常驻并收起此菜单栏弹窗" : "保持隐藏桌面贴纸（仅顶部菜单栏保留入口）")
            }

            Button {
                HapticsEngine.snap()
                switchStage(to: isExpanded ? .compact : .expanded)
            } label: {
                Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: btnSide, height: btnSide)
                    .background(palette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .onHover { visibilityBox.updateInteractiveHover($0) }
            .help(isExpanded ? "折回紧凑日签贴纸（⌘E）" : "展卷完整节气月历与四果果袋（⌘E）")
        }
    }

    private func taskListScrollArea(items: [TaskItem]) -> some View {
        Group {
            if items.isEmpty && store.foldedCompletedCountForSelectedDay == 0 {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        ForEach(FruitKind.allCases) { fk in
                            FruitEmblemCanvas(kind: fk, size: 18, mode: .flat, solo: true, palette: palette)
                        }
                    }
                    .opacity(0.85)
                    Text(store.selectedDayYMD == store.todayYMD ? "今日诸事清朗 · 在下方串入新果子" : "该日暂无安排 · 直接在下方记签即落此日")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 12)
                .background(palette.card.opacity(0.45), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 4.5) {
                        ForEach(items) { item in
                            buildTaskRow(for: item)
                                .id(item.id)
                        }

                        if store.foldedCompletedCountForSelectedDay > 0 {
                            HStack(spacing: 6) {
                                Text("已收纳 \(store.foldedCompletedCountForSelectedDay) 项已完成（统计保留）")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                Spacer()
                                Button(store.isShowingFoldedCompleted ? "折起隐藏" : "展开查看") {
                                    HapticsEngine.tick()
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        store.toggleShowFoldedCompleted()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.brand)

                                Button("恢复列表") {
                                    HapticsEngine.tick()
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                        store.restoreFoldedCompletedForSelectedDay()
                                    }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(palette.trayBg.opacity(0.85), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        }
                    }
                    .padding(.top, 1)
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private func buildTaskRow(for item: TaskItem) -> some View {
        TaskRowView(
            task: item,
            subtasks: store.subtasksByParent[item.id] ?? [],
            isSubtasksExpanded: store.expandedSubtaskParentIDs.contains(item.id),
            isSubtasksRecentlyCleared: store.recentlyClearedSubtaskParentID == item.id,
            isHighlighted: highlightedTaskID == item.id || store.highlightedTaskID == item.realTaskID,
            isPendingSealPrompt: store.pendingSealPromptTaskID == item.realTaskID,
            isPendingServeSetup: store.pendingServeRuleTaskID == item.realTaskID,
            todayYMD: store.todayYMD,
            timeZone: store.activeTimeZone,
            lists: store.lists,
            palette: palette,
            cardSize: cardSize,
            dragSession: dragSession,
            onEndDragSession: {
                dragSession.endDrag(coordinator: store, cardSize: cardSize)
            },
            onAiDecompose: { title, notes in
                let onlineSess: AuthSession? = (store.storageMode == .online) ? store.authSession : nil
                let remoteTaskID: Int? = (store.storageMode == .online && item.realTaskID > 0) ? item.realTaskID : nil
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
                store.reorderSubtasks(parentID: item.realTaskID, orderedSubtaskIDs: orderedIDs)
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
            onToggleComplete: { t, sx, sy in
                store.toggleComplete(t, sourceNormX: sx, sourceNormY: sy)
            },
            onToggleExpandSubtasks: {
                if store.expandedSubtaskParentIDs.contains(item.id) {
                    store.expandedSubtaskParentIDs.remove(item.id)
                } else {
                    store.expandedSubtaskParentIDs.insert(item.id)
                }
                store.reloadAllFromActiveRepo()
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
                store.updateTask(item, listID: .some(lid))
            },
            onSaveEdit: { nextTitle, nextNotes, nextPrio, nextListID in
                store.updateTask(item, title: nextTitle, notes: nextNotes, listID: .some(nextListID), priority: nextPrio)
            },
            onFocusTask: {
                store.toggleFocusZipper(locked: true, taskTitle: item.title, taskID: item.realTaskID)
                store.isIncenseCurtainOpen = true
            },
            onEraseDelete: {
                store.deleteTaskWithEraser(item)
            }
        )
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
