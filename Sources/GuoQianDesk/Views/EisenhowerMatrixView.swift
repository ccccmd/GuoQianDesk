import AppKit
import GuoQianDeskCore
import SwiftUI

/// 「科学四象限（重要 × 紧急）」宣纸四宫格视图（对标时光序四象限核心能力并融入四果铺美学）：
/// - 四宫格标签位果子一律采用实色（`.flat` + `solo: true`，严守 `AGENTS.md`）；
/// - 格内待办使用未做线稿（`.line`）/ 已成实色或倾斜墨印（`.flat` / `PlainRingOrStampView`）；
/// - 支持格内直接点选完成、右键移入其余象限/设倒数签，以及按住卡片跨宫格物理钟摆拖拽自动调优先级与排期（一键可撤销）。
public struct EisenhowerMatrixView: View {
    public let tasks: [TaskItem]
    public let subtasksByParent: [Int: [TaskItem]]
    public let lists: [TaskList]
    public let todayYMD: String
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var cardSize: CGSize = CGSize(width: 404, height: 736)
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

    private let columns = [
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7)
    ]

    public init(
        tasks: [TaskItem],
        subtasksByParent: [Int: [TaskItem]],
        lists: [TaskList],
        todayYMD: String,
        timeZone: TimeZone,
        palette: OrchardPalette,
        cardSize: CGSize = CGSize(width: 404, height: 736),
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
        onApplyServePreset: ((TaskItem, TennisServePreset) -> Void)? = nil
    ) {
        self.tasks = tasks
        self.subtasksByParent = subtasksByParent
        self.lists = lists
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
            onApplyServePreset: onApplyServePreset
        )
    }
}

private struct QuadrantCellCard: View {
    let quadrant: EisenhowerQuadrant
    let items: [TaskItem]
    let subtasksByParent: [Int: [TaskItem]]
    let lists: [TaskList]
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

    private var pendingCount: Int {
        items.filter { $0.status == .pending }.count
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
            // 象限表头（标签位果子固定实色 flat）
            HStack(spacing: 4.5) {
                FruitEmblemCanvas(
                    kind: quadrant.representativeFruit,
                    size: 13.5,
                    mode: .flat,
                    solo: true,
                    tiny: true,
                    palette: palette
                )

                Text(quadrant.title)
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)

                Text(quadrant.subtitle)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)

                Spacer(minLength: 2)

                Text("\(pendingCount)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(pendingCount > 0 ? quadrantAccent : palette.inkFaint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        pendingCount > 0 ? quadrantAccent.opacity(0.13) : palette.trayBg,
                        in: Capsule()
                    )
            }

            Divider()
                .overlay(palette.line.opacity(0.75))

            if items.isEmpty {
                VStack(spacing: 3) {
                    Spacer(minLength: 4)
                    Text("暂无此象限果签")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint.opacity(0.8))
                    Text("可拖入待办自动调级")
                        .font(.system(size: 8.5))
                        .foregroundStyle(palette.inkFaint.opacity(0.6))
                    Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 3.5) {
                        ForEach(items) { item in
                            QuadrantCompactTaskRow(
                                task: item,
                                subtasks: subtasksByParent[item.id] ?? [],
                                lists: lists,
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
                                onApplyServePreset: onApplyServePreset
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
                    .fill(palette.card.opacity(0.86))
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

    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false
    @ViewState private var checkboxNormCenter: CGPoint = CGPoint(x: 0.25, y: 0.65)

    private var isDone: Bool {
        task.status == .done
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

    var body: some View {
        let hm = TimeZoneHelper.hm(of: task.effectiveISO, in: timeZone)
        let showHM = (hm != nil && hm != "00:00")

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

            if !subtasks.isEmpty {
                let doneSub = subtasks.filter { $0.status == .done }.count
                MiniSubtaskSkewerBadge(
                    done: doneSub,
                    total: subtasks.count,
                    fruit: task.fruitKind ?? .tanghulu,
                    palette: palette
                )
                .padding(.top, 1)
            } else if showHM, let clock = hm {
                Text(clock)
                    .font(.system(size: 9, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
                    .padding(.top, 1)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4.5)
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
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(isHovered ? palette.cardRaised : palette.cardRaised.opacity(0.55))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .strokeBorder(palette.line.opacity(0.75), lineWidth: 0.8)
        )
        .onHover { h in
            isHovered = h
        }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                palette: palette,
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
        .contextMenu {
            if task.isSyntheticCompletionRow {
                Button("撤回此次完成打卡") { onToggleComplete(task, nil, nil) }
            } else {
                Button("编辑果签…") { showEditPopover = true }
                ForEach(EisenhowerQuadrant.allCases.filter { $0 != currentQuadrant }) { targetQ in
                    Button("移入「\(targetQ.title)」（\(targetQ.subtitle)）") {
                        onMoveToQuadrant(task, targetQ)
                    }
                }
                if task.recur == nil {
                    Divider()
                    Button("改期至今天") { onRescheduleTask(task, 0) }
                    Button("顺延至明天") { onRescheduleTask(task, 1) }
                    Button("顺延至 7 天后") { onRescheduleTask(task, 7) }
                }
                Divider()
                Button("开启宋式焚香专注") {
                    onFocusTask(task)
                }
                Button("设为置顶吉日倒数签") {
                    onPinAsCountdown(task, task.title, task.notes, task.list_id)
                }
                Divider()
                Button("抹去任务（可摘回）", role: .destructive) {
                    onEraseDeleteTask(task)
                }
            }
        }
    }
}
