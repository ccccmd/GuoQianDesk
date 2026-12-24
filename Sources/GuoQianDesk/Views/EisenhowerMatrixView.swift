import AppKit
import GuoQianDeskCore
import SwiftUI

/// 「科学四象限（重要 × 紧急）」宣纸四宫格视图：
/// - 四宫格标签位果子一律采用实色（`.flat` + `solo: true`，严守 `AGENTS.md`）；
/// - 格内待办使用未做线稿（`.line`）/ 已成实色或倾斜墨印（`.flat` / `PlainRingOrStampView`）；
/// - 右键与悬停 `…` 统一挂载全定制 `OrchardTaskActionPopover`（零系统 `.contextMenu`）。
public struct EisenhowerMatrixView: View {
    public let tasks: [TaskItem]
    public let subtasksByParent: [Int: [TaskItem]]
    public let lists: [TaskList]
    public var availableTags: [TaskTag]
    public let todayYMD: String
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var cardSize: CGSize = CGSize(width: 404, height: 576)
    @ObservedObject public var dragSession: StickerDragSession
    public let onEndDragSession: () -> Void
    public let onToggleComplete: (TaskItem, Double?, Double?) -> Void
    public let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    public let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    public let onFocusTask: (TaskItem) -> Void
    public let onRescheduleTask: (TaskItem, Int) -> Void
    public let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    public let onEraseDeleteTask: (TaskItem) -> Void
    public var chainMembersProvider: ((TaskItem) -> [TaskItem])?
    public var onAiDecompose: ((TaskItem, String, String) async -> [DecomposeStepItem])?
    public var onCommitDecomposedSteps: ((TaskItem, [DecomposeStepItem]) -> Void)?
    public var onAppendChainContinuation: ((TaskItem, String) -> Void)?
    public var onUnlinkChain: ((TaskItem) -> Void)?
    public var onApplyServePreset: ((TaskItem, TennisServePreset) -> Void)?
    public var onSaveDetailedTask: ((TaskItem, TaskDetailedEditSubmission) -> Void)?

    public init(
        tasks: [TaskItem],
        subtasksByParent: [Int: [TaskItem]],
        lists: [TaskList],
        availableTags: [TaskTag] = [],
        todayYMD: String,
        timeZone: TimeZone,
        palette: OrchardPalette,
        cardSize: CGSize = CGSize(width: 404, height: 576),
        dragSession: StickerDragSession,
        onEndDragSession: @escaping () -> Void,
        onToggleComplete: @escaping (TaskItem, Double?, Double?) -> Void,
        onMoveToQuadrant: @escaping (TaskItem, EisenhowerQuadrant) -> Void,
        onPinAsCountdown: @escaping (TaskItem, String, String, Int?) -> Void,
        onFocusTask: @escaping (TaskItem) -> Void,
        onRescheduleTask: @escaping (TaskItem, Int) -> Void,
        onSaveEditTask: @escaping (TaskItem, String, String, Int, Int?) -> Void,
        onEraseDeleteTask: @escaping (TaskItem) -> Void,
        chainMembersProvider: ((TaskItem) -> [TaskItem])? = nil,
        onAiDecompose: ((TaskItem, String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: ((TaskItem, [DecomposeStepItem]) -> Void)? = nil,
        onAppendChainContinuation: ((TaskItem, String) -> Void)? = nil,
        onUnlinkChain: ((TaskItem) -> Void)? = nil,
        onApplyServePreset: ((TaskItem, TennisServePreset) -> Void)? = nil,
        onSaveDetailedTask: ((TaskItem, TaskDetailedEditSubmission) -> Void)? = nil
    ) {
        self.tasks = tasks
        self.subtasksByParent = subtasksByParent
        self.lists = lists
        self.availableTags = availableTags
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.palette = palette
        self.cardSize = cardSize
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onToggleComplete = onToggleComplete
        self.onMoveToQuadrant = onMoveToQuadrant
        self.onPinAsCountdown = onPinAsCountdown
        self.onFocusTask = onFocusTask
        self.onRescheduleTask = onRescheduleTask
        self.onSaveEditTask = onSaveEditTask
        self.onEraseDeleteTask = onEraseDeleteTask
        self.chainMembersProvider = chainMembersProvider
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onAppendChainContinuation = onAppendChainContinuation
        self.onUnlinkChain = onUnlinkChain
        self.onApplyServePreset = onApplyServePreset
        self.onSaveDetailedTask = onSaveDetailedTask
    }

    private var groupedByQuadrant: [EisenhowerQuadrant: [TaskItem]] {
        var map: [EisenhowerQuadrant: [TaskItem]] = [:]
        for q in EisenhowerQuadrant.allCases {
            map[q] = []
        }
        for item in tasks {
            let q = EisenhowerQuadrant.classify(task: item, todayYMD: todayYMD, in: timeZone)
            map[q, default: []].append(item)
        }
        return map
    }

    public var body: some View {
        let grouped = groupedByQuadrant

        VStack(spacing: 6) {
            HStack(spacing: 6) {
                quadrantCard(for: .urgentImportant, grouped: grouped)
                quadrantCard(for: .notUrgentImportant, grouped: grouped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 6) {
                quadrantCard(for: .urgentNotImportant, grouped: grouped)
                quadrantCard(for: .routine, grouped: grouped)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quadrantCard(
        for quadrant: EisenhowerQuadrant,
        grouped: [EisenhowerQuadrant: [TaskItem]]
    ) -> some View {
        QuadrantCellCard(
            quadrant: quadrant,
            items: grouped[quadrant] ?? [],
            subtasksByParent: subtasksByParent,
            lists: lists,
            availableTags: availableTags,
            todayYMD: todayYMD,
            timeZone: timeZone,
            palette: palette,
            cardSize: cardSize,
            dragSession: dragSession,
            onEndDragSession: onEndDragSession,
            onToggleComplete: onToggleComplete,
            onMoveToQuadrant: onMoveToQuadrant,
            onPinAsCountdown: onPinAsCountdown,
            onFocusTask: onFocusTask,
            onRescheduleTask: onRescheduleTask,
            onSaveEditTask: onSaveEditTask,
            onEraseDeleteTask: onEraseDeleteTask,
            chainMembersProvider: chainMembersProvider,
            onAiDecompose: onAiDecompose,
            onCommitDecomposedSteps: onCommitDecomposedSteps,
            onAppendChainContinuation: onAppendChainContinuation,
            onUnlinkChain: onUnlinkChain,
            onApplyServePreset: onApplyServePreset,
            onSaveDetailedTask: onSaveDetailedTask
        )
    }
}

private struct QuadrantCellCard: View {
    let quadrant: EisenhowerQuadrant
    let items: [TaskItem]
    let subtasksByParent: [Int: [TaskItem]]
    let lists: [TaskList]
    let availableTags: [TaskTag]
    let todayYMD: String
    let timeZone: TimeZone
    let palette: OrchardPalette
    let cardSize: CGSize
    @ObservedObject var dragSession: StickerDragSession
    let onEndDragSession: () -> Void
    let onToggleComplete: (TaskItem, Double?, Double?) -> Void
    let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    let onFocusTask: (TaskItem) -> Void
    let onRescheduleTask: (TaskItem, Int) -> Void
    let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    let onEraseDeleteTask: (TaskItem) -> Void
    let chainMembersProvider: ((TaskItem) -> [TaskItem])?
    let onAiDecompose: ((TaskItem, String, String) async -> [DecomposeStepItem])?
    let onCommitDecomposedSteps: ((TaskItem, [DecomposeStepItem]) -> Void)?
    let onAppendChainContinuation: ((TaskItem, String) -> Void)?
    let onUnlinkChain: ((TaskItem) -> Void)?
    let onApplyServePreset: ((TaskItem, TennisServePreset) -> Void)?
    let onSaveDetailedTask: ((TaskItem, TaskDetailedEditSubmission) -> Void)?

    private var pendingItems: [TaskItem] {
        items.filter { $0.status == .pending }
    }

    private var doneCountInQuadrant: Int {
        items.filter { $0.status == .done }.count
    }

    private var pendingCount: Int {
        pendingItems.count
    }

    private var isDropTarget: Bool {
        dragSession.hoveredQuadrant == quadrant
    }

    private var quadrantAccent: Color {
        switch quadrant {
        case .urgentImportant: return palette.brand
        case .notUrgentImportant: return palette.fruitCat(.tennis)
        case .urgentNotImportant: return palette.fruitCat(.lemon)
        case .routine: return palette.fruitCat(.bread)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                FruitEmblemCanvas(
                    kind: quadrant.representativeFruit,
                    size: 13.5,
                    mode: .flat,
                    solo: true,
                    tiny: true,
                    palette: palette
                )

                Text(quadrant.title)
                    .font(.system(size: 10.8, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(quadrant.subtitle)
                    .font(.system(size: 9.0, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 2)

                if doneCountInQuadrant > 0 {
                    Text("✓\(doneCountInQuadrant)")
                        .font(.system(size: 8.8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.statusJade)
                        .help("本象限今日已完成 \(doneCountInQuadrant) 项")
                }

                Text("\(pendingCount)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(pendingCount > 0 ? quadrantAccent : palette.inkFaint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        pendingCount > 0 ? quadrantAccent.opacity(0.14) : palette.wellBg,
                        in: Capsule(style: .circular)
                    )
            }

            OrchardHairline(palette: palette, opacity: 0.78)

            if pendingItems.isEmpty {
                VStack(spacing: 3) {
                    Spacer(minLength: 4)
                    Text(doneCountInQuadrant > 0 ? "本象限待办已清空" : "暂无此类待办")
                        .font(.system(size: 9.8, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Text(doneCountInQuadrant > 0 ? "已完成 \(doneCountInQuadrant) 项 · 可将其他任务拖入此处" : "把任务拖到这里可调整优先级")
                        .font(.system(size: 8.8, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(pendingItems) { item in
                            QuadrantCompactTaskRow(
                                task: item,
                                subtasks: subtasksByParent[item.id] ?? [],
                                lists: lists,
                                availableTags: availableTags,
                                currentQuadrant: quadrant,
                                todayYMD: todayYMD,
                                timeZone: timeZone,
                                palette: palette,
                                cardSize: cardSize,
                                dragSession: dragSession,
                                onEndDragSession: onEndDragSession,
                                onToggleComplete: onToggleComplete,
                                onMoveToQuadrant: onMoveToQuadrant,
                                onPinAsCountdown: onPinAsCountdown,
                                onFocusTask: onFocusTask,
                                onRescheduleTask: onRescheduleTask,
                                onSaveEditTask: onSaveEditTask,
                                onEraseDeleteTask: onEraseDeleteTask,
                                chainMembersProvider: chainMembersProvider,
                                onAiDecompose: onAiDecompose,
                                onCommitDecomposedSteps: onCommitDecomposedSteps,
                                onAppendChainContinuation: onAppendChainContinuation,
                                onUnlinkChain: onUnlinkChain,
                                onApplyServePreset: onApplyServePreset,
                                onSaveDetailedTask: onSaveDetailedTask
                            )
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .fill(palette.card.opacity(0.88))
                if isDropTarget {
                    MagneticDropTargetHalo(color: quadrantAccent, cornerRadius: OrchardRadius.m)
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(isDropTarget ? quadrantAccent : palette.line, lineWidth: isDropTarget ? 1.3 : 1.0)
        )
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        dragSession.registerQuadrant(
                            quadrant,
                            frame: geo.frame(in: .named("StickerCardSpace"))
                        )
                    }
                    .onChange(of: geo.frame(in: .named("StickerCardSpace"))) { _, next in
                        dragSession.registerQuadrant(quadrant, frame: next)
                    }
            }
        )
        .onDisappear {
            dragSession.unregisterQuadrant(quadrant)
        }
    }
}

private struct QuadrantCompactTaskRow: View {
    let task: TaskItem
    let subtasks: [TaskItem]
    let lists: [TaskList]
    let availableTags: [TaskTag]
    let currentQuadrant: EisenhowerQuadrant
    let todayYMD: String
    let timeZone: TimeZone
    let palette: OrchardPalette
    let cardSize: CGSize
    @ObservedObject var dragSession: StickerDragSession
    let onEndDragSession: () -> Void
    let onToggleComplete: (TaskItem, Double?, Double?) -> Void
    let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    let onFocusTask: (TaskItem) -> Void
    let onRescheduleTask: (TaskItem, Int) -> Void
    let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    let onEraseDeleteTask: (TaskItem) -> Void
    let chainMembersProvider: ((TaskItem) -> [TaskItem])?
    let onAiDecompose: ((TaskItem, String, String) async -> [DecomposeStepItem])?
    let onCommitDecomposedSteps: ((TaskItem, [DecomposeStepItem]) -> Void)?
    let onAppendChainContinuation: ((TaskItem, String) -> Void)?
    let onUnlinkChain: ((TaskItem) -> Void)?
    let onApplyServePreset: ((TaskItem, TennisServePreset) -> Void)?
    let onSaveDetailedTask: ((TaskItem, TaskDetailedEditSubmission) -> Void)?

    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false
    @ViewState private var showActionPopover: Bool = false
    @ViewState private var checkboxNormCenter: CGPoint = CGPoint(x: 0.25, y: 0.65)

    private var isDone: Bool {
        task.status == .done
    }

    private var overdueDays: Int {
        guard !isDone else { return 0 }
        return TimeZoneHelper.dueBadgeText(effectiveISO: task.effectiveISO, todayYMD: todayYMD, in: timeZone)?.overdueDays ?? 0
    }

    private var isFutureRecurringBlocked: Bool {
        if task.virtualOccurrence { return true }
        if task.recur != nil,
           let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: timeZone),
           effYMD > todayYMD {
            return true
        }
        return false
    }

    @ViewBuilder
    private func quadrantActionMenu(dismiss: @escaping () -> Void) -> some View {
        OrchardTaskActionPopover(
            task: task,
            lists: lists,
            todayYMD: todayYMD,
            overdueDays: overdueDays,
            activeQuadrant: currentQuadrant,
            palette: palette,
            onEdit: task.isSyntheticCompletionRow ? nil : { showEditPopover = true },
            onFocus: task.isSyntheticCompletionRow ? nil : { onFocusTask(task) },
            onReschedule: task.recur == nil ? { onRescheduleTask(task, $0) } : nil,
            onMoveList: { nextListID in
                guard nextListID != task.list_id else { return }
                onSaveEditTask(task, task.title, task.notes, task.priority, nextListID)
            },
            onMoveToQuadrant: { targetQ in
                onMoveToQuadrant(task, targetQ)
            },
            onPinAsCountdown: {
                onPinAsCountdown(task, task.title, task.notes, task.list_id)
            },
            onUndoSyntheticCompletion: {
                onToggleComplete(task, nil, nil)
            },
            onDelete: {
                onEraseDeleteTask(task)
            },
            dismiss: dismiss
        )
    }

    var body: some View {
        let hm = TimeZoneHelper.hm(of: task.effectiveISO, in: timeZone)
        let showHM = (hm != nil && hm != "00:00")

        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .top, spacing: 5) {
                Button {
                    guard !isFutureRecurringBlocked else { return }
                    HapticsEngine.stamp()
                    onToggleComplete(task, Double(checkboxNormCenter.x), Double(checkboxNormCenter.y))
                } label: {
                    if let fk = task.fruitKind {
                        FruitEmblemCanvas(
                            kind: fk,
                            size: 14.5,
                            mode: isDone ? .flat : .line,
                            solo: true,
                            tiny: true,
                            palette: palette
                        )
                    } else {
                        PlainRingOrStampView(
                            size: 13.5,
                            isDone: isDone,
                            customColorHex: task.list?.color,
                            palette: palette
                        )
                    }
                }
                .buttonStyle(.plain)
                .disabled(isFutureRecurringBlocked)
                .padding(.top, 1)
                .background(
                    GeometryReader { cbGeo in
                        Color.clear
                            .onAppear {
                                let f = cbGeo.frame(in: .named("StickerCardSpace"))
                                if cardSize.width > 0 && cardSize.height > 0 {
                                    checkboxNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                                }
                            }
                            .onChange(of: cbGeo.frame(in: .named("StickerCardSpace"))) { _, f in
                                if cardSize.width > 0 && cardSize.height > 0 {
                                    checkboxNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                                }
                            }
                    }
                )

                Text(task.title)
                    .font(.system(size: 10.5, weight: isDone ? .regular : .medium))
                    .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                    .strikethrough(isDone, color: palette.inkFaint)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !task.isSyntheticCompletionRow else { return }
                        showEditPopover = true
                    }

                if isHovered || showActionPopover {
                    Button {
                        HapticsEngine.tick()
                        showActionPopover.toggle()
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(showActionPopover ? palette.brand : palette.inkSoft)
                    }
                    .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: showActionPopover, size: 17))
                    .popover(isPresented: $showActionPopover, arrowEdge: .trailing) {
                        quadrantActionMenu {
                            showActionPopover = false
                        }
                        .orchardPopoverChrome(palette: palette)
                    }
                } else if overdueDays > 0 {
                    Text("逾期\(overdueDays)天")
                        .font(.system(size: 8.8, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.top, 1)
                } else if showHM, let clock = hm {
                    Text(clock)
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.top, 1)
                }
            }

            if !subtasks.isEmpty {
                HStack(spacing: 4) {
                    Spacer().frame(width: 19)
                    MiniSubtaskSkewerBadge(
                        done: subtasks.filter { $0.status == .done }.count,
                        total: subtasks.count,
                        fruit: task.fruitKind ?? .tanghulu,
                        maxBerries: 3,
                        palette: palette
                    )
                    if showHM, let clock = hm, (isHovered || overdueDays > 0) {
                        Text(clock)
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 5.5)
        .padding(.vertical, 4)
        .gesture(
            (!isDone && !task.isSyntheticCompletionRow && !task.virtualOccurrence && task.recur == nil)
                ? DragGesture(minimumDistance: 5, coordinateSpace: .named("StickerCardSpace"))
                    .onChanged { val in
                        dragSession.beginOrUpdateDrag(task: task, locationInCard: val.location)
                    }
                    .onEnded { _ in
                        onEndDragSession()
                    }
                : nil
        )
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered ? palette.cardRaised : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(isHovered ? palette.lineStrong : Color.clear, lineWidth: 0.85)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.line.opacity(isHovered ? 0.0 : 0.55))
                .frame(height: 0.8)
                .padding(.leading, 20)
        }
        .onHover { isHovered = $0 }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                availableTags: availableTags,
                palette: palette,
                timeZone: timeZone,
                todayYMD: todayYMD,
                chainMembers: chainMembersProvider?(task) ?? [],
                onAiDecompose: onAiDecompose.map { action in
                    { nextTitle, nextNotes in
                        await action(task, nextTitle, nextNotes)
                    }
                },
                onCommitDecomposedSteps: onCommitDecomposedSteps.map { action in
                    { steps in
                        action(task, steps)
                        showEditPopover = false
                    }
                },
                onPinAsCountdown: { nextTitle, nextNotes, nextListID in
                    onPinAsCountdown(task, nextTitle, nextNotes, nextListID)
                    showEditPopover = false
                },
                onAppendChainContinuation: onAppendChainContinuation.map { action in
                    { contTitle in
                        action(task, contTitle)
                        showEditPopover = false
                    }
                },
                onUnlinkChain: onUnlinkChain.map { action in
                    {
                        action(task)
                        showEditPopover = false
                    }
                },
                onApplyServePreset: onApplyServePreset.map { action in
                    { preset in
                        action(task, preset)
                        showEditPopover = false
                    }
                },
                onSaveDetailed: onSaveDetailedTask.map { action in
                    { sub in
                        action(task, sub)
                        showEditPopover = false
                    }
                },
                onSave: { nextTitle, nextNotes, nextPrio, nextListID in
                    onSaveEditTask(task, nextTitle, nextNotes, nextPrio, nextListID)
                    showEditPopover = false
                },
                onReschedule: { offset in
                    onRescheduleTask(task, offset)
                    showEditPopover = false
                },
                onErase: {
                    showEditPopover = false
                    onEraseDeleteTask(task)
                },
                onCancel: {
                    showEditPopover = false
                }
            )
        }
        .orchardContextPopover(palette: palette) { dismiss in
            quadrantActionMenu(dismiss: dismiss)
        }
    }
}
