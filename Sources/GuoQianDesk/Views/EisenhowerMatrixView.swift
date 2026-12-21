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
    @ObservedObject public var dragSession: StickerDragSession
    public let onEndDragSession: () -> Void
    public let onToggleComplete: (TaskItem) -> Void
    public let onInkBloom: (TaskItem) -> Void
    public let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    public let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    public let onFocusTask: (TaskItem) -> Void
    public let onRescheduleTask: (TaskItem, Int) -> Void
    public let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    public let onEraseDeleteTask: (TaskItem) -> Void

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
        dragSession: StickerDragSession,
        onEndDragSession: @escaping () -> Void,
        onToggleComplete: @escaping (TaskItem) -> Void,
        onInkBloom: @escaping (TaskItem) -> Void,
        onMoveToQuadrant: @escaping (TaskItem, EisenhowerQuadrant) -> Void,
        onPinAsCountdown: @escaping (TaskItem, String, String, Int?) -> Void,
        onFocusTask: @escaping (TaskItem) -> Void,
        onRescheduleTask: @escaping (TaskItem, Int) -> Void,
        onSaveEditTask: @escaping (TaskItem, String, String, Int, Int?) -> Void,
        onEraseDeleteTask: @escaping (TaskItem) -> Void
    ) {
        self.tasks = tasks
        self.subtasksByParent = subtasksByParent
        self.lists = lists
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.palette = palette
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onToggleComplete = onToggleComplete
        self.onInkBloom = onInkBloom
        self.onMoveToQuadrant = onMoveToQuadrant
        self.onPinAsCountdown = onPinAsCountdown
        self.onFocusTask = onFocusTask
        self.onRescheduleTask = onRescheduleTask
        self.onSaveEditTask = onSaveEditTask
        self.onEraseDeleteTask = onEraseDeleteTask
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
            dragSession: dragSession,
            onEndDragSession: onEndDragSession,
            onToggleComplete: onToggleComplete,
            onInkBloom: onInkBloom,
            onMoveToQuadrant: onMoveToQuadrant,
            onPinAsCountdown: onPinAsCountdown,
            onFocusTask: onFocusTask,
            onRescheduleTask: onRescheduleTask,
            onSaveEditTask: onSaveEditTask,
            onEraseDeleteTask: onEraseDeleteTask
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
    @ObservedObject var dragSession: StickerDragSession
    let onEndDragSession: () -> Void
    let onToggleComplete: (TaskItem) -> Void
    let onInkBloom: (TaskItem) -> Void
    let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    let onFocusTask: (TaskItem) -> Void
    let onRescheduleTask: (TaskItem, Int) -> Void
    let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    let onEraseDeleteTask: (TaskItem) -> Void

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
                    .font(.system(size: 8.5, weight: .medium))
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
                ScrollView(.vertical, showsIndicators: false) {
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
                                dragSession: dragSession,
                                onEndDragSession: onEndDragSession,
                                onToggleComplete: onToggleComplete,
                                onInkBloom: onInkBloom,
                                onMoveToQuadrant: onMoveToQuadrant,
                                onPinAsCountdown: onPinAsCountdown,
                                onFocusTask: onFocusTask,
                                onRescheduleTask: onRescheduleTask,
                                onSaveEditTask: onSaveEditTask,
                                onEraseDeleteTask: onEraseDeleteTask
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
    @ObservedObject var dragSession: StickerDragSession
    let onEndDragSession: () -> Void
    let onToggleComplete: (TaskItem) -> Void
    let onInkBloom: (TaskItem) -> Void
    let onMoveToQuadrant: (TaskItem, EisenhowerQuadrant) -> Void
    let onPinAsCountdown: (TaskItem, String, String, Int?) -> Void
    let onFocusTask: (TaskItem) -> Void
    let onRescheduleTask: (TaskItem, Int) -> Void
    let onSaveEditTask: (TaskItem, String, String, Int, Int?) -> Void
    let onEraseDeleteTask: (TaskItem) -> Void

    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false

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

        HStack(spacing: 5) {
            Button {
                guard !isFutureRecurringBlocked else { return }
                HapticsEngine.stamp()
                onInkBloom(task)
                onToggleComplete(task)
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

            Text(task.title)
                .font(.system(size: 10.5, weight: isDone ? .regular : .medium))
                .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                .strikethrough(isDone, color: palette.inkFaint)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !task.isSyntheticCompletionRow else { return }
                    showEditPopover = true
                }

            if !subtasks.isEmpty {
                let doneSub = subtasks.filter { $0.status == .done }.count
                Text("\(doneSub)/\(subtasks.count)")
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.fruitCat(.tanghulu))
            } else if showHM, let clock = hm {
                Text(clock)
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
            }

            // 未做非虚拟任务右侧微拖拽手把（循环任务仅支持跨象限调优先级，普通任务同时支持拖入月历/时辰轴）
            if !isDone && !task.isSyntheticCompletionRow && !task.virtualOccurrence {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(isHovered ? palette.inkSoft : palette.inkFaint.opacity(0.45))
                    .frame(width: 12, height: 16)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 3, coordinateSpace: .named("StickerCardSpace"))
                            .onChanged { val in
                                dragSession.beginOrUpdateDrag(task: task, locationInCard: val.location)
                            }
                            .onEnded { _ in
                                onEndDragSession()
                            }
                    )
                    .help(task.recur != nil ? "按住拖至其他象限调整优先级" : "按住拖至其他象限自动调优先级/排期，或拖入上方月历/时辰轴")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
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
                onPinAsCountdown: { nextTitle, nextNotes, nextListID in
                    onPinAsCountdown(task, nextTitle, nextNotes, nextListID)
                    showEditPopover = false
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
                Button("撤回此次完成打卡") { onToggleComplete(task) }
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
