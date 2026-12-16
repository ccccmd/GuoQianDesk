import GuoQianDeskCore
import SwiftUI

/// 单卡三阶弹簧折笺主界面（桌面悬浮贴纸与顶部菜单栏弹窗同源渲染）：
/// - Stage 0 `edgeRibbon`：贴边 `26 × 192 pt` 宣纸竹签呼吸感应条（鼠标移入丝滑弹开）；
/// - Stage 1 `compact`：紧凑日签贴纸 `340 × 324 pt`（手撕台历日头 + 今日竹签 + 7日周历带 + 待办流 + 荧光笔速记）；
/// - Stage 2 `expanded`：展卷全览笺 `376 × 642 pt`（手撕台历 + 拉链专注舱 + 6×7 拟物翻页月历 + 磨砂果袋扇形探卡 + 完整任务串 + 软胶橡皮擦抹净条）。
public struct StickerRootView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public var isMenuBarPopover: Bool = false
    public var onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)?
    public var onRequestDockEdge: (() -> Void)?

    @ViewState private var hoverPoint: CGPoint?
    @ViewState private var showSettings: Bool = false

    public init(
        store: WorkspaceCoordinator,
        isMenuBarPopover: Bool = false,
        onRequestStageResize: ((WorkspaceCoordinator.CardStage) -> Void)? = nil,
        onRequestDockEdge: (() -> Void)? = nil
    ) {
        self.store = store
        self.isMenuBarPopover = isMenuBarPopover
        self.onRequestStageResize = onRequestStageResize
        self.onRequestDockEdge = onRequestDockEdge
    }

    private var palette: OrchardPalette {
        OrchardPalette.resolve(store.themeStyle)
    }

    private var effectiveStage: WorkspaceCoordinator.CardStage {
        if isMenuBarPopover {
            return store.cardStage == .edgeRibbon ? .compact : store.cardStage
        }
        return store.cardStage
    }

    public var body: some View {
        ZStack {
            if effectiveStage == .edgeRibbon {
                edgeBreathingRibbonBody
            } else {
                mainCardBody
            }
        }
        .sheet(isPresented: $showSettings) {
            StorageSettingsSheet(store: store, palette: palette) {
                showSettings = false
            }
        }
    }

    // MARK: - Stage 0: 屏幕边缘 26pt 宣纸竹签呼吸感应条

    private var edgeBreathingRibbonBody: some View {
        let pendingCount = store.todayTasks.filter { $0.status == .pending }.count
        return ZStack {
            XuanGlassCardSurface(
                palette: palette,
                themeStyle: store.themeStyle,
                paperOpacity: store.paperOpacity,
                cornerRadius: 13,
                hoverLocation: nil
            )

            VStack(spacing: 7) {
                Circle()
                    .fill(store.isFocusLocked ? Color(hex: "#CFDC5A") : palette.brand)
                    .frame(width: 6, height: 6)

                ForEach(FruitKind.allCases) { fk in
                    FruitEmblemCanvas(kind: fk, size: 14, mode: .flat, solo: true, tiny: true, palette: palette)
                }

                Rectangle()
                    .fill(palette.stickCore)
                    .frame(width: 2, height: 26)

                Text("\(pendingCount)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.ink)
            }
            .padding(.vertical, 10)
        }
        .frame(width: 26, height: 192)
        .onHover { entering in
            if entering {
                HapticsEngine.snap()
                switchStage(to: .compact)
            }
        }
        .onTapGesture {
            HapticsEngine.snap()
            switchStage(to: .compact)
        }
        .help("果签贴边呼吸签 · 移入展开今日签")
    }

    // MARK: - Stage 1 & Stage 2: 紧凑贴纸 ↔ 展卷全览笺

    private var mainCardBody: some View {
        let isExpanded = (effectiveStage == .expanded)
        let doneTodayCount = store.todayTasks.filter { $0.status == .done }.count

        return ZStack {
            XuanGlassCardSurface(
                palette: palette,
                themeStyle: store.themeStyle,
                paperOpacity: store.paperOpacity,
                cornerRadius: OrchardRadius.l,
                hoverLocation: hoverPoint
            )

            VStack(spacing: isExpanded ? 8 : 7) {
                // 1. 页头：手撕台历日牌 + 单机/联机状态灵动豆 + 桌面图钉/贴边/设置/展卷按钮
                headerToolbar(isExpanded: isExpanded)

                // 2. 今日立体竹签进度串
                ProgressSkewerView(
                    tasks: store.todayTasks,
                    arrivingKeys: store.arrivingKeys,
                    palette: palette,
                    maxVisible: isExpanded ? 9 : 7,
                    orbSize: isExpanded ? 23 : 21
                )

                // 3. 展卷态专属：黄铜细齿拉链番茄专注舱
                if isExpanded || store.isFocusLocked {
                    ZipperFocusCapsule(
                        isLocked: store.isFocusLocked,
                        remainingSeconds: store.focusRemainingSeconds,
                        durationMinutes: store.focusDurationMinutes,
                        palette: palette,
                        onToggleLock: { locked in
                            store.toggleFocusZipper(locked: locked)
                        }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // 4. 日历区：紧凑态 7 日折页周历带 ↔ 展卷态 6 × 7 拟物翻页节气月历
                if isExpanded {
                    MonthCalendarFolioView(
                        year: store.viewingYear,
                        month: store.viewingMonth,
                        gridDays: store.monthGridDays,
                        selectedDayYMD: store.selectedDayYMD,
                        todayYMD: store.todayYMD,
                        summaries: store.monthSummaries,
                        palette: palette,
                        onSelectDay: { store.selectDay($0) },
                        onShiftMonth: { store.shiftMonth(by: $0) },
                        onJumpToday: { store.jumpToToday() },
                        onCollapse: { switchStage(to: .compact) }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                } else {
                    MiniWeekRibbonView(
                        weekDays: store.currentWeekDays,
                        selectedDayYMD: store.selectedDayYMD,
                        todayYMD: store.todayYMD,
                        summaries: store.monthSummaries,
                        palette: palette,
                        onSelectDay: { store.selectDay($0) },
                        onExpandMonth: { switchStage(to: .expanded) }
                    )
                }

                // 5. 展卷态专属：半透明磨砂宣纸果袋「悬停扇形探卡」分类栏
                if isExpanded {
                    FrostedBasketPocketBar(
                        lists: store.lists,
                        totalTaskCount: store.selectedDayTasks.filter { $0.status == .pending }.count,
                        activeFilter: store.basketFilter,
                        palette: palette,
                        previewProvider: { store.previewTasks(for: $0, limit: 3) },
                        onSelectFilter: { store.basketFilter = $0 }
                    )
                }

                // 6. 四果待办任务串列表
                taskListScrollArea

                // 7. 展卷态且今日有已完成项时：浮现朱砂软胶橡皮擦一键抹净滑轨！
                if isExpanded && doneTodayCount > 0 && store.selectedDayYMD == store.todayYMD {
                    EraserDeletePill(
                        label: "滑动橡皮擦 · 抹净今日 \(doneTodayCount) 项已完成",
                        palette: palette,
                        height: 30,
                        onErased: {
                            store.sweepCompletedTodayWithEraser()
                        }
                    )
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }

                // 8. 底部水彩荧光笔实时分词一句话速记框
                QuickCaptureBarView(
                    lists: store.lists,
                    tags: store.tags,
                    timeZone: store.activeTimeZone,
                    palette: palette,
                    onSubmitText: { raw in
                        store.quickAdd(rawInput: raw)
                    }
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)

            // 9. 顶层叠加动效：飞果入签抛物线 + 「今日收签」朱砂方印 + Sonner 层叠弹簧撤销小笺
            if let flight = store.activeFlight {
                FlyingFruitArcOverlay(event: flight, palette: palette)
            }

            if store.celebrationSealVisible {
                TodayClearedSealOverlay(palette: palette)
                    .allowsHitTesting(false)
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
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                hoverPoint = pt
            case .ended:
                hoverPoint = nil
            }
        }
        // 隐藏快捷键触发器：⌘E 切换折笺展卷，⌘, 打开存储与外观设置舱
        .background(
            Group {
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
            }
            .frame(width: 0, height: 0)
        )
    }

    // MARK: - 子区块构建

    private func headerToolbar(isExpanded: Bool) -> some View {
        HStack(spacing: 5) {
            TearOffDayBadge(
                dayYMD: store.selectedDayYMD,
                isToday: store.selectedDayYMD == store.todayYMD,
                almanac: store.almanac,
                palette: palette,
                onTapToday: { store.jumpToToday() }
            )

            Spacer(minLength: 4)

            // 单机 / 联机同步状态呼吸灵动豆（点击直达双模存储切换舱）
            Button {
                HapticsEngine.tick()
                showSettings = true
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(
                            store.storageMode == .online
                                ? (store.syncErrorBanner == nil ? Color(hex: "#36B37E") : palette.fruitFill(.lemon))
                                : palette.stickCore
                        )
                        .frame(width: 6, height: 6)
                    Text(store.storageMode == .online ? (store.isSyncing ? "同步…" : "联机") : "单机")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    if store.pendingOutboxCount > 0 {
                        Text("↑\(store.pendingOutboxCount)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.brand)
                    }
                }
                .padding(.horizontal, 6.5)
                .frame(height: 22)
                .background(palette.card.opacity(0.82), in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(store.storageMode == .online ? "\(store.lastSyncText)（点击切换单机/联机）" : "单机本地存储模式（点击添加网络存储或改本地目录）")

            if !isMenuBarPopover {
                // 钉在桌面壁纸层 ↔ 全局悬浮置顶 一键切换图钉
                Button {
                    HapticsEngine.tick()
                    store.pinMode = (store.pinMode == .desktopWallpaper) ? .floatingTop : .desktopWallpaper
                } label: {
                    Image(systemName: store.pinMode == .floatingTop ? "pin.fill" : "pin.slash")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(store.pinMode == .floatingTop ? palette.brand : palette.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(palette.card.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help(store.pinMode == .floatingTop ? "当前：全局悬浮置顶（点击切为钉在桌面壁纸层不挡窗口）" : "当前：钉在桌面壁纸层（点击切为全局悬浮置顶）")

                // 缩回屏幕边缘化为竹签呼吸条按钮
                Button {
                    HapticsEngine.snap()
                    onRequestDockEdge?()
                    switchStage(to: .edgeRibbon)
                } label: {
                    Image(systemName: "sidebar.trailing")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(palette.card.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("磁吸贴边收合为 26pt 竹签呼吸条")
            }

            // 弹簧展卷 / 收拢按钮
            Button {
                HapticsEngine.snap()
                switchStage(to: isExpanded ? .compact : .expanded)
            } label: {
                Image(systemName: isExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(palette.card.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "折回紧凑日签贴纸（⌘E）" : "展卷完整节气月历与四果果袋（⌘E）")

            // 设置按钮
            Button {
                HapticsEngine.tick()
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(palette.card.opacity(0.75), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("存储模式、外观氛围与版本设置（⌘,）")
        }
    }

    private var taskListScrollArea: some View {
        let items = store.filteredTasksForDisplay
        return Group {
            if items.isEmpty {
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
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4.5) {
                        ForEach(items) { item in
                            TaskRowView(
                                task: item,
                                subtasks: store.subtasksByParent[item.id] ?? [],
                                isSubtasksExpanded: store.expandedSubtaskParentIDs.contains(item.id),
                                todayYMD: store.todayYMD,
                                timeZone: store.activeTimeZone,
                                lists: store.lists,
                                palette: palette,
                                onToggleComplete: { store.toggleComplete($0) },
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
                                onSaveEdit: { nextTitle, nextNotes, nextPrio in
                                    store.updateTask(item, title: nextTitle, notes: nextNotes, priority: nextPrio)
                                },
                                onFocusTask: {
                                    store.toggleFocusZipper(locked: true, taskTitle: item.title)
                                },
                                onEraseDelete: {
                                    store.deleteTaskWithEraser(item)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func switchStage(to next: WorkspaceCoordinator.CardStage) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.84)) {
            store.cardStage = next
        }
        onRequestStageResize?(next)
    }
}
