import AppKit
import GuoQianDeskCore
import SwiftUI

public struct TaskDetailedEditSubmission {
    public let title: String
    public let notes: String
    public let priority: Int
    public let listID: Int?
    public let hasDate: Bool
    public let dateYMD: String
    public let dueDateYMD: String?
    public let hasTime: Bool
    public let hour: Int
    public let minute: Int
    public let hasReminder: Bool
    public let recurChoice: String?
    public let tagNames: [String]?
    public let subtaskTitles: [String]

    public init(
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
        tagNames: [String]? = nil,
        subtaskTitles: [String] = []
    ) {
        self.title = title
        self.notes = notes
        self.priority = priority
        self.listID = listID
        self.hasDate = hasDate
        self.dateYMD = dateYMD
        self.dueDateYMD = dueDateYMD
        self.hasTime = hasTime
        self.hour = hour
        self.minute = minute
        self.hasReminder = hasReminder
        self.recurChoice = recurChoice
        self.tagNames = tagNames
        self.subtaskTitles = subtaskTitles
    }
}

// MARK: - 1. 馆藏文房定制任务快捷菜单卡 `OrchardTaskActionPopover`（彻底取代系统灰底 `.contextMenu` 与二级 `Menu`）

public struct OrchardTaskActionPopover: View {
    public let task: TaskItem
    public let lists: [TaskList]
    public let todayYMD: String
    public var overdueDays: Int = 0
    public var isSubtasksExpanded: Bool = false
    public var activeQuadrant: EisenhowerQuadrant? = nil
    public let palette: OrchardPalette
    public var onEdit: (() -> Void)? = nil
    public var onFocus: (() -> Void)? = nil
    public var onReschedule: ((Int) -> Void)? = nil
    public var onMoveToSomeday: (() -> Void)? = nil
    public var onMoveList: ((Int?) -> Void)? = nil
    public var onMoveToQuadrant: ((EisenhowerQuadrant) -> Void)? = nil
    public var onToggleExpandSubtasks: (() -> Void)? = nil
    public var onPinAsCountdown: (() -> Void)? = nil
    public var onSealProject: (() -> Void)? = nil
    public var onSliceLemonIcebreaker: ((Bool) -> Void)? = nil
    public var onEnterBatchMode: (() -> Void)? = nil
    public var onUndoSyntheticCompletion: (() -> Void)? = nil
    public var onDelete: (() -> Void)? = nil
    public let dismiss: () -> Void

    @ViewState private var hoveredTile: String? = nil

    public init(
        task: TaskItem,
        lists: [TaskList],
        todayYMD: String,
        overdueDays: Int = 0,
        isSubtasksExpanded: Bool = false,
        activeQuadrant: EisenhowerQuadrant? = nil,
        palette: OrchardPalette,
        onEdit: (() -> Void)? = nil,
        onFocus: (() -> Void)? = nil,
        onReschedule: ((Int) -> Void)? = nil,
        onMoveToSomeday: (() -> Void)? = nil,
        onMoveList: ((Int?) -> Void)? = nil,
        onMoveToQuadrant: ((EisenhowerQuadrant) -> Void)? = nil,
        onToggleExpandSubtasks: (() -> Void)? = nil,
        onPinAsCountdown: (() -> Void)? = nil,
        onSealProject: (() -> Void)? = nil,
        onSliceLemonIcebreaker: ((Bool) -> Void)? = nil,
        onEnterBatchMode: (() -> Void)? = nil,
        onUndoSyntheticCompletion: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        dismiss: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.todayYMD = todayYMD
        self.overdueDays = overdueDays
        self.isSubtasksExpanded = isSubtasksExpanded
        self.activeQuadrant = activeQuadrant
        self.palette = palette
        self.onEdit = onEdit
        self.onFocus = onFocus
        self.onReschedule = onReschedule
        self.onMoveToSomeday = onMoveToSomeday
        self.onMoveList = onMoveList
        self.onMoveToQuadrant = onMoveToQuadrant
        self.onToggleExpandSubtasks = onToggleExpandSubtasks
        self.onPinAsCountdown = onPinAsCountdown
        self.onSealProject = onSealProject
        self.onSliceLemonIcebreaker = onSliceLemonIcebreaker
        self.onEnterBatchMode = onEnterBatchMode
        self.onUndoSyntheticCompletion = onUndoSyntheticCompletion
        self.onDelete = onDelete
        self.dismiss = dismiss
    }

    private var nextMondayOffset: Int {
        let dow = TimeZoneHelper.weekday0Sun(forYMD: todayYMD)
        return dow == 0 ? 1 : (8 - dow)
    }

    public var body: some View {
        let isDone = (task.status == .done)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let fk = task.fruitKind {
                    FruitEmblemCanvas(kind: fk, size: 13, mode: .flat, solo: true, tiny: true, palette: palette)
                } else {
                    PlainRingOrStampView(size: 12, isDone: isDone, customColorHex: task.list?.color, palette: palette)
                }
                Text(task.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)

            OrchardHairline(palette: palette, opacity: 0.78)

            if task.isSyntheticCompletionRow {
                if let undoLog = onUndoSyntheticCompletion {
                    OrchardMenuRow("取消本次打卡完成", systemImage: "arrow.uturn.backward", palette: palette) {
                        dismiss()
                        undoLog()
                    }
                }
            } else {
                // 1. 顶部高频双联方印卡：编辑详情 / 专注此项
                if onEdit != nil || onFocus != nil {
                    HStack(spacing: 5) {
                        if let edit = onEdit {
                            topBentoAction(id: "edit", title: "编辑详情", icon: "slider.horizontal.3", tint: palette.ink) {
                                dismiss()
                                edit()
                            }
                        }
                        if let focus = onFocus {
                            topBentoAction(id: "focus", title: "专注此项", icon: "timer", tint: palette.statusJade) {
                                dismiss()
                                focus()
                            }
                        }
                    }
                }

                // 2. 四果专属快捷动作（糖葫芦满串归档 / 柠檬 5 分钟破冰）
                if !isDone && task.fruitKind == .tanghulu && task.subtasks.total > 0 && task.subtasks.done == task.subtasks.total,
                   let seal = onSealProject {
                    OrchardMenuRow("完成项目并归档", systemImage: "seal.fill", accentTint: palette.brand, palette: palette) {
                        dismiss()
                        seal()
                    }
                }

                if !isDone && (overdueDays >= 1 || task.fruitKind == .lemon),
                   let slice = onSliceLemonIcebreaker {
                    OrchardMenuRow("拆出 5 分钟第一步", systemImage: "scissors", accentTint: palette.fruitCat(.lemon), palette: palette) {
                        dismiss()
                        slice(false)
                    }
                    OrchardMenuRow("拆出第一步并专注 5 分钟", systemImage: "bolt.fill", accentTint: palette.fruitCat(.lemon), palette: palette) {
                        dismiss()
                        slice(true)
                    }
                }

                // 3. 快捷改期纸签带（今天 / 明天 / 下周一 / 待定）
                if task.recur == nil, let resched = onReschedule {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text("修改日期")
                            .font(.system(size: 9.2, weight: .semibold))
                            .foregroundStyle(palette.inkFaint)
                            .padding(.horizontal, 4)

                        HStack(spacing: 4) {
                            let taskDay = TimeZoneHelper.ymd(of: task.effectiveISO, in: .current)
                            quickSlipButton(id: "d0", label: "今天", isCurrent: task.bucket != .someday && taskDay == todayYMD) {
                                dismiss()
                                resched(0)
                            }
                            quickSlipButton(id: "d1", label: "明天", isCurrent: task.bucket != .someday && taskDay == TimeZoneHelper.shiftYMD(todayYMD, days: 1)) {
                                dismiss()
                                resched(1)
                            }
                            quickSlipButton(id: "dMon", label: "下周一", isCurrent: task.bucket != .someday && taskDay == TimeZoneHelper.shiftYMD(todayYMD, days: nextMondayOffset)) {
                                dismiss()
                                resched(nextMondayOffset)
                            }
                            if let someday = onMoveToSomeday, task.bucket != .someday {
                                quickSlipButton(id: "someday", label: "待定", isCurrent: false) {
                                    dismiss()
                                    someday()
                                }
                            }
                        }
                    }
                }

                // 4. 内联清单归属切换
                if let moveList = onMoveList {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text("所属清单")
                            .font(.system(size: 9.2, weight: .semibold))
                            .foregroundStyle(palette.inkFaint)
                            .padding(.horizontal, 4)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                let isInbox = (task.list_id == nil)
                                Button {
                                    HapticsEngine.tick()
                                    dismiss()
                                    if !isInbox { moveList(nil) }
                                } label: {
                                    HStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .strokeBorder(palette.inkSoft, lineWidth: 1.15)
                                            .frame(width: 9, height: 9)
                                        Text("收集箱")
                                            .font(.system(size: 9.5, weight: isInbox ? .bold : .medium))
                                    }
                                    .foregroundStyle(isInbox ? palette.ink : palette.inkSoft)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(isInbox ? palette.cardRaised : palette.trayBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(isInbox ? palette.inkSoft : palette.line, lineWidth: isInbox ? 1.0 : 0.85)
                                    )
                                }
                                .buttonStyle(OrchardPressScaleStyle())

                                ForEach(lists.filter { $0.kind != .lemon }) { lst in
                                    let active = (task.list_id == lst.id)
                                    let customCol = Color(hex: lst.color)
                                    Button {
                                        HapticsEngine.tick()
                                        dismiss()
                                        // 严守 `AGENTS.md`：移到原清单是空操作、不断延续链
                                        if !active { moveList(lst.id) }
                                    } label: {
                                        HStack(spacing: 3) {
                                            if let fk = lst.kind.fruit {
                                                FruitEmblemCanvas(kind: fk, size: 11.5, mode: .flat, solo: true, tiny: true, palette: palette)
                                            } else {
                                                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                                    .fill(customCol)
                                                    .frame(width: 9, height: 9)
                                            }
                                            Text(lst.shortName)
                                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                        }
                                        .foregroundStyle(active ? palette.ink : palette.inkSoft)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(
                                            active
                                                ? (lst.kind.fruit.map { palette.fruitTone($0) } ?? customCol.opacity(palette.isDark ? 0.24 : 0.14))
                                                : palette.trayBg,
                                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(
                                                    active ? (lst.kind.fruit.map { palette.fruitCat($0) } ?? customCol) : palette.line,
                                                    lineWidth: active ? 1.0 : 0.85
                                                )
                                        )
                                    }
                                    .buttonStyle(OrchardPressScaleStyle())
                                }
                            }
                            .padding(.horizontal, 1)
                        }
                    }
                }

                // 5. 四象限调级（在四象限视图内打开时展示）
                if let moveQ = onMoveToQuadrant {
                    VStack(alignment: .leading, spacing: 3.5) {
                        Text("移至象限")
                            .font(.system(size: 9.2, weight: .semibold))
                            .foregroundStyle(palette.inkFaint)
                            .padding(.horizontal, 4)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 4), GridItem(.flexible(), spacing: 4)], spacing: 4) {
                            ForEach(EisenhowerQuadrant.allCases) { targetQ in
                                let isCur = (targetQ == activeQuadrant)
                                Button {
                                    guard !isCur else { return }
                                    HapticsEngine.tick()
                                    dismiss()
                                    moveQ(targetQ)
                                } label: {
                                    Text(targetQ.title)
                                        .font(.system(size: 9.5, weight: isCur ? .bold : .medium))
                                        .foregroundStyle(isCur ? palette.brand : palette.inkSoft)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 3.5)
                                        .background(isCur ? palette.brandSoft : palette.trayBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(isCur ? palette.brand.opacity(0.6) : palette.line, lineWidth: 0.85)
                                        )
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .disabled(isCur)
                            }
                        }
                    }
                }

                OrchardHairline(palette: palette, opacity: 0.72)

                // 6. 辅助动作组（子任务 / 倒数日 / 批量选择 / 两步确认删除）
                VStack(spacing: 2) {
                    if let toggleSubs = onToggleExpandSubtasks {
                        OrchardMenuRow(
                            isSubtasksExpanded ? "收起子任务" : "展开 / 添加子任务",
                            systemImage: "list.bullet.indent",
                            palette: palette
                        ) {
                            dismiss()
                            toggleSubs()
                        }
                    }

                    if let pinCD = onPinAsCountdown {
                        OrchardMenuRow("设为置顶倒数日", systemImage: "pin", palette: palette) {
                            dismiss()
                            pinCD()
                        }
                    }

                    if let enterBatch = onEnterBatchMode {
                        OrchardMenuRow("批量选择任务", systemImage: "checklist", palette: palette) {
                            dismiss()
                            enterBatch()
                        }
                    }

                    if let del = onDelete {
                        OrchardMenuRow(
                            "删除任务",
                            confirmTitle: "再点确认删除",
                            systemImage: "trash",
                            isDestructive: true,
                            requiresTwoStepConfirm: true,
                            palette: palette
                        ) {
                            dismiss()
                            del()
                        }
                    }
                }
            }
        }
        .padding(9)
        .frame(width: 238, alignment: .leading)
    }

    private func topBentoAction(
        id: String,
        title: String,
        icon: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        let hov = (hoveredTile == id)
        return Button {
            HapticsEngine.tick()
            action()
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 10.2, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                hov ? palette.cardRaised : palette.trayBg.opacity(0.86),
                in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    .strokeBorder(hov ? palette.lineStrong : palette.line, lineWidth: 0.9)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { h in hoveredTile = h ? id : (hoveredTile == id ? nil : hoveredTile) }
    }

    private func quickSlipButton(id: String, label: String, isCurrent: Bool = false, action: @escaping () -> Void) -> some View {
        let hov = (hoveredTile == id)
        return Button {
            HapticsEngine.tick()
            action()
        } label: {
            Text(label)
                .font(.system(size: 9.5, weight: (isCurrent || hov) ? .bold : .medium))
                .foregroundStyle(isCurrent ? palette.brandDeep : (hov ? palette.brand : palette.inkSoft))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3.5)
                .background(
                    (isCurrent || hov) ? palette.brandSoft : palette.wellBg,
                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder((isCurrent || hov) ? palette.brand.opacity(0.55) : palette.line, lineWidth: 0.85)
                )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { h in hoveredTile = h ? id : (hoveredTile == id ? nil : hoveredTile) }
    }
}

// MARK: - 2. 四果任务行 `TaskRowView`（支持多选整理态、悬停 `…` 文房快捷卡、圆角方签标签、竖竹签子步骤）

public struct TaskRowView: View {
    public let task: TaskItem
    public let subtasks: [TaskItem]
    public let isSubtasksExpanded: Bool
    public let isSubtasksRecentlyCleared: Bool
    public let isHighlighted: Bool
    public var isPendingSealPrompt: Bool = false
    public var isPendingServeSetup: Bool = false
    public var isBatchMode: Bool = false
    public var isBatchSelected: Bool = false
    public var inlinePrimaryActionTitle: String? = nil
    public let todayYMD: String
    public let timeZone: TimeZone
    public let lists: [TaskList]
    public var availableTags: [TaskTag] = []
    public let palette: OrchardPalette
    public var cardSize: CGSize = CGSize(width: 368, height: 364)
    public var dragSession: StickerDragSession?
    public var onEndDragSession: (() -> Void)?
    public var onToggleBatchSelect: (() -> Void)? = nil
    public var onEnterBatchMode: (() -> Void)? = nil
    public var onInlinePrimaryAction: (() -> Void)? = nil
    public var onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    public var onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    public var onPinAsCountdown: ((String, String, Int?) -> Void)?
    public var chainMembersProvider: (() -> [TaskItem])?
    public var onSelectChainMember: ((TaskItem) -> Void)?
    public var onAppendChainContinuation: ((String) -> Void)?
    public var onUnlinkChain: (() -> Void)?
    public var onReorderSubtasks: (([Int]) -> Void)?
    public var onRenameSubtask: ((TaskItem, String) -> Void)?
    public var onDeleteSubtask: ((TaskItem) -> Void)?
    public var onSealProject: (() -> Void)?
    public var onApplyServePreset: ((TennisServePreset) -> Void)?
    public var onSliceLemonIcebreaker: ((Bool) -> Void)?
    public var onMoveToSomeday: (() -> Void)?
    public var onSaveDetailedEdit: ((TaskDetailedEditSubmission) -> Void)?
    public let onToggleComplete: (TaskItem, Double?, Double?) -> Void
    public let onToggleExpandSubtasks: () -> Void
    public let onAddSubtask: (String) -> Void
    public let onReschedule: (Int) -> Void
    public let onMoveList: (Int?) -> Void
    public let onSaveEdit: (String, String, Int, Int?) -> Void
    public let onFocusTask: () -> Void
    public let onEraseDelete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false
    @ViewState private var showActionPopover: Bool = false
    @ViewState private var showServePresetPopover: Bool = false
    @ViewState private var newSubtaskTitle: String = ""
    @ViewState private var editingSubtaskID: Int? = nil
    @ViewState private var editingSubtaskText: String = ""
    @ViewState private var hoveredSubtaskID: Int? = nil
    @ViewState private var brushSlashAt: Date? = nil
    @ViewState private var fruitBurstAt: Date? = nil
    @ViewState private var isPressingCard: Bool = false
    @ViewState private var pendingCompleteLock: Bool = false
    @ViewState private var isCheckboxHovered: Bool = false
    @ViewState private var isFocusQuickHovered: Bool = false
    @ViewState private var checkboxNormCenter: CGPoint = CGPoint(x: 0.09, y: 0.64)

    public init(
        task: TaskItem,
        subtasks: [TaskItem],
        isSubtasksExpanded: Bool,
        isSubtasksRecentlyCleared: Bool = false,
        isHighlighted: Bool = false,
        isPendingSealPrompt: Bool = false,
        isPendingServeSetup: Bool = false,
        isBatchMode: Bool = false,
        isBatchSelected: Bool = false,
        inlinePrimaryActionTitle: String? = nil,
        todayYMD: String,
        timeZone: TimeZone,
        lists: [TaskList],
        availableTags: [TaskTag] = [],
        palette: OrchardPalette,
        cardSize: CGSize = CGSize(width: 368, height: 364),
        dragSession: StickerDragSession? = nil,
        onEndDragSession: (() -> Void)? = nil,
        onToggleBatchSelect: (() -> Void)? = nil,
        onEnterBatchMode: (() -> Void)? = nil,
        onInlinePrimaryAction: (() -> Void)? = nil,
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        chainMembersProvider: (() -> [TaskItem])? = nil,
        onSelectChainMember: ((TaskItem) -> Void)? = nil,
        onAppendChainContinuation: ((String) -> Void)? = nil,
        onUnlinkChain: (() -> Void)? = nil,
        onReorderSubtasks: (([Int]) -> Void)? = nil,
        onRenameSubtask: ((TaskItem, String) -> Void)? = nil,
        onDeleteSubtask: ((TaskItem) -> Void)? = nil,
        onSealProject: (() -> Void)? = nil,
        onApplyServePreset: ((TennisServePreset) -> Void)? = nil,
        onSliceLemonIcebreaker: ((Bool) -> Void)? = nil,
        onMoveToSomeday: (() -> Void)? = nil,
        onSaveDetailedEdit: ((TaskDetailedEditSubmission) -> Void)? = nil,
        onToggleComplete: @escaping (TaskItem, Double?, Double?) -> Void,
        onToggleExpandSubtasks: @escaping () -> Void,
        onAddSubtask: @escaping (String) -> Void,
        onReschedule: @escaping (Int) -> Void,
        onMoveList: @escaping (Int?) -> Void,
        onSaveEdit: @escaping (String, String, Int, Int?) -> Void,
        onFocusTask: @escaping () -> Void,
        onEraseDelete: @escaping () -> Void
    ) {
        self.task = task
        self.subtasks = subtasks
        self.isSubtasksExpanded = isSubtasksExpanded
        self.isSubtasksRecentlyCleared = isSubtasksRecentlyCleared
        self.isHighlighted = isHighlighted
        self.isPendingSealPrompt = isPendingSealPrompt
        self.isPendingServeSetup = isPendingServeSetup
        self.isBatchMode = isBatchMode
        self.isBatchSelected = isBatchSelected
        self.inlinePrimaryActionTitle = inlinePrimaryActionTitle
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.lists = lists
        self.availableTags = availableTags
        self.palette = palette
        self.cardSize = cardSize
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onToggleBatchSelect = onToggleBatchSelect
        self.onEnterBatchMode = onEnterBatchMode
        self.onInlinePrimaryAction = onInlinePrimaryAction
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
        self.chainMembersProvider = chainMembersProvider
        self.onSelectChainMember = onSelectChainMember
        self.onAppendChainContinuation = onAppendChainContinuation
        self.onUnlinkChain = onUnlinkChain
        self.onReorderSubtasks = onReorderSubtasks
        self.onRenameSubtask = onRenameSubtask
        self.onDeleteSubtask = onDeleteSubtask
        self.onSealProject = onSealProject
        self.onApplyServePreset = onApplyServePreset
        self.onSliceLemonIcebreaker = onSliceLemonIcebreaker
        self.onMoveToSomeday = onMoveToSomeday
        self.onSaveDetailedEdit = onSaveDetailedEdit
        self.onToggleComplete = onToggleComplete
        self.onToggleExpandSubtasks = onToggleExpandSubtasks
        self.onAddSubtask = onAddSubtask
        self.onReschedule = onReschedule
        self.onMoveList = onMoveList
        self.onSaveEdit = onSaveEdit
        self.onFocusTask = onFocusTask
        self.onEraseDelete = onEraseDelete
    }

    private var dueInfo: (text: String, overdueDays: Int)? {
        guard task.status == .pending else { return nil }
        return TimeZoneHelper.dueBadgeText(effectiveISO: task.effectiveISO, todayYMD: todayYMD, in: timeZone)
    }

    private var overdueDays: Int {
        dueInfo?.overdueDays ?? 0
    }

    private var customListInfo: TaskList? {
        guard let lid = task.list_id else { return nil }
        if let found = lists.first(where: { $0.id == lid }), found.kind == .custom {
            return found
        }
        if let embedded = task.list, embedded.kind == .custom {
            return embedded
        }
        return nil
    }

    private func triggerTwoStageCompletion() {
        guard !task.virtualOccurrence, !pendingCompleteLock else { return }
        HapticsEngine.stamp()
        let srcX = Double(checkboxNormCenter.x)
        let srcY = Double(checkboxNormCenter.y)

        if task.status == .done {
            withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                onToggleComplete(task, srcX, srcY)
            }
            return
        }

        // 第一拍（0–160ms）：原地弹亮静谧青玉勾 + 标题同步平滑划灰线，让眼睛清晰感知「做完了」
        withAnimation(reduceMotion ? nil : OrchardMotion.checkBounce) {
            pendingCompleteLock = true
        }

        // 第二拍（175ms 呼吸停顿后）：带临界阻尼弹簧事务重排归位到底部已完成区
        Task { @MainActor in
            if !reduceMotion {
                try? await Task.sleep(nanoseconds: 175_000_000)
            }
            withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                onToggleComplete(task, srcX, srcY)
            }
            try? await Task.sleep(nanoseconds: 180_000_000)
            pendingCompleteLock = false
        }
    }

    @ViewBuilder
    private func buildActionPopoverContent(dismiss: @escaping () -> Void) -> some View {
        OrchardTaskActionPopover(
            task: task,
            lists: lists,
            todayYMD: todayYMD,
            overdueDays: overdueDays,
            isSubtasksExpanded: isSubtasksExpanded,
            palette: palette,
            onEdit: task.isSyntheticCompletionRow ? nil : { showEditPopover = true },
            onFocus: task.isSyntheticCompletionRow ? nil : onFocusTask,
            onReschedule: task.recur == nil ? onReschedule : nil,
            onMoveToSomeday: (task.recur == nil && task.bucket != .someday) ? onMoveToSomeday : nil,
            onMoveList: onMoveList,
            onToggleExpandSubtasks: onToggleExpandSubtasks,
            onPinAsCountdown: onPinAsCountdown.map { action in
                { action(task.title, task.notes, task.list_id) }
            },
            onSealProject: onSealProject,
            onSliceLemonIcebreaker: onSliceLemonIcebreaker,
            onEnterBatchMode: isBatchMode ? nil : onEnterBatchMode,
            onUndoSyntheticCompletion: { onToggleComplete(task, nil, nil) },
            onDelete: onEraseDelete,
            dismiss: dismiss
        )
    }

    private var checkboxRingTint: Color {
        if let fruit = task.fruitKind {
            return palette.fruitFill(fruit)
        }
        if let hex = task.list?.color ?? customListInfo?.color, !hex.isEmpty {
            return Color(hex: hex)
        }
        return palette.lineStrong
    }

    public var body: some View {
        let isDone = (task.status == .done)
        let isVisuallyDone = isDone || pendingCompleteLock
        let isSyntheticLog = task.isSyntheticCompletionRow
        let customList = customListInfo
        let hasSecondMetaRow = !task.tags.isEmpty || task.recur != nil || isSyntheticLog || customList != nil

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8.5) {
                // 1. 左侧唯一勾选徽标（严守 `AGENTS.md`：任务行上的勾选钮就是所属清单的果子［未做线稿 / 做完实色］；收集箱/自建清单用带清单色的素圈，做完盖下微倾墨印，彻底根除双圆并排冗余！）
                if isBatchMode && !isSyntheticLog {
                    OrchardCheckbox(
                        isOn: Binding(
                            get: { isBatchSelected },
                            set: { _ in onToggleBatchSelect?() }
                        ),
                        palette: palette
                    )
                    .frame(width: 18, height: 18)
                } else {
                    Button {
                        triggerTwoStageCompletion()
                    } label: {
                        ZStack {
                            if pendingCompleteLock && !isDone {
                                Circle()
                                    .strokeBorder(
                                        (task.fruitKind.map { palette.fruitFill($0) } ?? palette.inkSoft).opacity(0.45),
                                        lineWidth: 1.5
                                    )
                                    .frame(width: 23, height: 23)
                                    .transition(.scale.combined(with: .opacity))
                            }

                            if let fruit = task.fruitKind {
                                FruitEmblemCanvas(
                                    kind: fruit,
                                    size: 18,
                                    mode: isVisuallyDone ? .flat : .line,
                                    solo: true,
                                    tiny: true,
                                    palette: palette
                                )
                            } else {
                                PlainRingOrStampView(
                                    size: 16.5,
                                    isDone: isVisuallyDone,
                                    customColorHex: task.list?.color ?? customList?.color,
                                    palette: palette
                                )
                            }
                        }
                        .scaleEffect(pendingCompleteLock && !isDone ? 1.14 : (isCheckboxHovered && !reduceMotion ? 1.06 : 1.0))
                        .frame(width: 20, height: 20)
                        .opacity(task.virtualOccurrence ? 0.42 : 1.0)
                    }
                    .buttonStyle(.plain)
                    .disabled(task.virtualOccurrence || pendingCompleteLock)
                    .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isCheckboxHovered)
                    .onHover { isCheckboxHovered = $0 }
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
                    .help(task.virtualOccurrence ? "未到日期的循环任务不可提前完成" : (isDone ? "点击取消完成" : "点击标记完成"))
                }

                // 2. 标题 + 迷你竹签串子任务进度（零灰补丁）+ 顺序任务果串 + 连续天数微标
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5.5) {
                        Text(task.title)
                            .font(.system(size: 12.5, weight: isVisuallyDone ? .regular : .medium))
                            .foregroundStyle(isVisuallyDone ? palette.inkFaint : palette.ink)
                            .strikethrough(isVisuallyDone, color: palette.inkFaint.opacity(0.78))
                            .lineLimit(1)
                            .layoutPriority(1)

                        if task.subtasks.total > 0 && !isSyntheticLog {
                            Button {
                                HapticsEngine.tick()
                                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                    onToggleExpandSubtasks()
                                }
                            } label: {
                                HStack(spacing: 2) {
                                    MiniSubtaskSkewerBadge(
                                        done: task.subtasks.done,
                                        total: task.subtasks.total,
                                        fruit: task.fruitKind ?? .tanghulu,
                                        maxBerries: 4,
                                        palette: palette
                                    )
                                    Image(systemName: isSubtasksExpanded ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 7.5, weight: .bold))
                                        .foregroundStyle(palette.inkFaint)
                                }
                            }
                            .buttonStyle(.plain)
                            .help(isSubtasksExpanded ? "收起子任务" : "展开子任务（\(task.subtasks.done)/\(task.subtasks.total)）")
                        }

                        if let chain = task.chain, !isSyntheticLog {
                            ChainSkewerBadgeView(
                                chain: chain,
                                currentTask: task,
                                fruit: task.fruitKind ?? .tanghulu,
                                palette: palette,
                                chainMembersProvider: chainMembersProvider,
                                onSelectMember: onSelectChainMember,
                                onAppendToTail: onAppendChainContinuation,
                                onUnlink: onUnlinkChain
                            )
                        }

                        if let streak = task.streak, streak >= 2 {
                            Text("连续\(streak)天")
                                .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(palette.inkFaint)
                        }
                    }

                    if hasSecondMetaRow {
                        HStack(spacing: 4.5) {
                            if let cl = customList {
                                let cCol = Color(hex: cl.color)
                                HStack(spacing: 2.5) {
                                    RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                                        .fill(cCol)
                                        .frame(width: 6.5, height: 6.5)
                                    Text(cl.shortName)
                                        .font(.system(size: 9.2, weight: .medium))
                                        .foregroundStyle(palette.inkFaint)
                                        .lineLimit(1)
                                }
                            }

                            if isSyntheticLog {
                                Text("今日已完成")
                                    .font(.system(size: 9.2, weight: .regular))
                                    .foregroundStyle(palette.inkFaint)
                            } else if let r = task.recur {
                                Text(r.summaryLabel)
                                    .font(.system(size: 9.2, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                    .lineLimit(1)
                            }

                            ForEach(task.tags.prefix(2)) { tag in
                                Text("#\(tag.name)")
                                    .font(.system(size: 9.0, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                    .lineLimit(1)
                            }

                            if task.tags.count > 2 {
                                Text("+\(task.tags.count - 2)")
                                    .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isSyntheticLog else { return }
                    if isBatchMode {
                        HapticsEngine.tick()
                        onToggleBatchSelect?()
                    } else {
                        showEditPopover = true
                    }
                }

                Spacer(minLength: 4)

                // 3. 行尾等宽时间/优先级信息 + 悬停微动作
                HStack(spacing: 4.5) {
                    if let inlineTitle = inlinePrimaryActionTitle, let inlineAction = onInlinePrimaryAction {
                        Button {
                            HapticsEngine.snap()
                            inlineAction()
                        } label: {
                            Text(inlineTitle)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(palette.trayBg, in: Capsule())
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                    }

                    if !isDone && !isSyntheticLog && task.fruitKind == .tennis && task.recur == nil,
                       (isPendingServeSetup || isHovered),
                       let applyServe = onApplyServePreset {
                        Button {
                            HapticsEngine.tick()
                            showServePresetPopover = true
                        } label: {
                            HStack(spacing: 2) {
                                Text("设重复")
                                    .font(.system(size: 9.2, weight: .semibold))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 7, weight: .bold))
                            }
                            .foregroundStyle(palette.inkSoft)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(palette.trayBg, in: Capsule())
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .popover(isPresented: $showServePresetPopover, arrowEdge: .bottom) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("选择重复周期")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.inkSoft)
                                    .padding(.horizontal, 6)
                                    .padding(.top, 2)
                                OrchardHairline(palette: palette, opacity: 0.7)
                                ForEach(TennisServePreset.allCases) { preset in
                                    OrchardMenuRow(
                                        preset.label,
                                        systemImage: "repeat",
                                        accentTint: palette.fruitCat(.tennis),
                                        palette: palette
                                    ) {
                                        showServePresetPopover = false
                                        applyServe(preset)
                                    }
                                }
                            }
                            .padding(7)
                            .frame(width: 152)
                            .orchardPopoverChrome(palette: palette)
                        }
                    }

                    if !isDone && !isSyntheticLog && task.fruitKind == .tanghulu &&
                        (isPendingSealPrompt || (task.subtasks.total > 0 && task.subtasks.done == task.subtasks.total)),
                       let sealAction = onSealProject {
                        Button {
                            HapticsEngine.stamp()
                            sealAction()
                        } label: {
                            Text("归档")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.onStatusJade)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.statusJadeFill, in: Capsule())
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .help("子任务已全部完成 · 点击完成并归档")
                    }

                    if !isDone && !isSyntheticLog &&
                        (isHovered && (overdueDays >= 1 || task.fruitKind == .lemon)),
                       let sliceAction = onSliceLemonIcebreaker {
                        Button {
                            HapticsEngine.tick()
                            sliceAction(false)
                        } label: {
                            Text("5分钟起步")
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundStyle(palette.fruitCat(.lemon))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.8)
                                .background(palette.fruitTone(.lemon), in: Capsule())
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                    }

                    if task.priority >= 2 && !isDone {
                        Text("紧急")
                            .font(.system(size: 9.2, weight: .semibold))
                            .foregroundStyle(palette.sealVermilion)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(palette.sealVermilion.opacity(0.11), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    } else if task.priority == 1 && !isDone {
                        Text("重要")
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(palette.priorityImportantInk)
                    }

                    if let info = dueInfo {
                        Text(info.overdueDays >= 7 ? "逾期 \(info.overdueDays)天" : info.text)
                            .font(.system(size: 10.2, weight: info.overdueDays > 0 ? .semibold : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(info.overdueDays > 0 ? palette.fruitCat(.lemon) : palette.inkFaint)
                    }

                    if !isBatchMode && (isHovered || showActionPopover) {
                        HStack(spacing: 3) {
                            if !isDone && !isSyntheticLog {
                                Button {
                                    HapticsEngine.snap()
                                    onFocusTask()
                                } label: {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(isFocusQuickHovered ? palette.statusJade : palette.inkSoft)
                                        .frame(width: 20, height: 20)
                                        .background(
                                            isFocusQuickHovered ? palette.completedFill : palette.cardRaised,
                                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: 0.85)
                                        )
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .onHover { isFocusQuickHovered = $0 }
                                .help("专注此任务")
                            }

                            Button {
                                HapticsEngine.tick()
                                showActionPopover.toggle()
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(showActionPopover ? palette.brand : palette.inkSoft)
                                    .frame(width: 20, height: 20)
                                    .background(
                                        showActionPopover ? palette.brandSoft : palette.cardRaised,
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(showActionPopover ? palette.brand.opacity(0.45) : palette.line, lineWidth: 0.85)
                                    )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .help("更多快捷操作（或右键点击）")
                            .popover(isPresented: $showActionPopover, arrowEdge: .trailing) {
                                buildActionPopoverContent {
                                    showActionPopover = false
                                }
                                .orchardPopoverChrome(palette: palette)
                            }
                        }
                        .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 7)
            .gesture(
                (!isBatchMode && !isDone && !isSyntheticLog && task.recur == nil && !task.virtualOccurrence && dragSession != nil)
                    ? DragGesture(minimumDistance: 5, coordinateSpace: .named("StickerCardSpace"))
                        .onChanged { g in
                            dragSession?.beginOrUpdateDrag(task: task, locationInCard: g.location)
                        }
                        .onEnded { _ in
                            onEndDragSession?()
                        }
                    : nil
            )

            // 4. 竹签脊线缩进子任务区（1.6pt 竹签脊线 + 四果微缩勾选钮）
            if isSubtasksExpanded && !isSyntheticLog {
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.stickCore.opacity(0.72))
                            .frame(width: 1.6)
                            .padding(.leading, 15)
                            .padding(.vertical, 3)

                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(subtasks.enumerated()), id: \.element.id) { subIdx, sub in
                                let subHovered = (hoveredSubtaskID == sub.id)
                                HStack(spacing: 7) {
                                    Button {
                                        HapticsEngine.tick()
                                        withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                            onToggleComplete(sub, nil, nil)
                                        }
                                    } label: {
                                        if let pFruit = task.fruitKind {
                                            FruitEmblemCanvas(
                                                kind: pFruit,
                                                size: 13.5,
                                                mode: sub.status == .done ? .flat : .line,
                                                solo: true,
                                                tiny: true,
                                                palette: palette
                                            )
                                        } else {
                                            PlainRingOrStampView(
                                                size: 13,
                                                isDone: sub.status == .done,
                                                customColorHex: task.list?.color ?? customList?.color,
                                                palette: palette
                                            )
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    if editingSubtaskID == sub.id, let renameSub = onRenameSubtask {
                                        OrchardTextField(
                                            "子任务标题",
                                            text: $editingSubtaskText,
                                            compact: true,
                                            palette: palette
                                        ) {
                                            let cleanSub = editingSubtaskText.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !cleanSub.isEmpty {
                                                renameSub(sub, cleanSub)
                                            }
                                            editingSubtaskID = nil
                                        }
                                        .onExitCommand {
                                            editingSubtaskID = nil
                                        }
                                    } else {
                                        Text(sub.title)
                                            .font(.system(size: 11.5, weight: .regular))
                                            .foregroundStyle(sub.status == .done ? palette.inkFaint : palette.inkSoft)
                                            .strikethrough(sub.status == .done, color: palette.inkFaint)
                                            .lineLimit(1)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                guard onRenameSubtask != nil else { return }
                                                editingSubtaskID = sub.id
                                                editingSubtaskText = sub.title
                                            }
                                    }
                                    Spacer(minLength: 4)

                                    if subHovered && subtasks.count >= 2, let reorder = onReorderSubtasks {
                                        HStack(spacing: 2) {
                                            Button {
                                                guard subIdx > 0 else { return }
                                                var ids = subtasks.map(\.id)
                                                ids.swapAt(subIdx, subIdx - 1)
                                                HapticsEngine.tick()
                                                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                                    reorder(ids)
                                                }
                                            } label: {
                                                Image(systemName: "chevron.up")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundStyle(subIdx > 0 ? palette.inkSoft : palette.line)
                                                    .frame(width: 17, height: 17)
                                                    .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(palette.line, lineWidth: 0.8))
                                            }
                                            .buttonStyle(OrchardPressScaleStyle())
                                            .disabled(subIdx == 0)

                                            Button {
                                                guard subIdx + 1 < subtasks.count else { return }
                                                var ids = subtasks.map(\.id)
                                                ids.swapAt(subIdx, subIdx + 1)
                                                HapticsEngine.tick()
                                                withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                                    reorder(ids)
                                                }
                                            } label: {
                                                Image(systemName: "chevron.down")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundStyle(subIdx + 1 < subtasks.count ? palette.inkSoft : palette.line)
                                                    .frame(width: 17, height: 17)
                                                    .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(palette.line, lineWidth: 0.8))
                                            }
                                            .buttonStyle(OrchardPressScaleStyle())
                                            .disabled(subIdx + 1 >= subtasks.count)
                                        }
                                    }

                                    if subHovered, let delSub = onDeleteSubtask {
                                        Button {
                                            HapticsEngine.tick()
                                            withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                                                delSub(sub)
                                            }
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 8.5, weight: .bold))
                                                .foregroundStyle(palette.sealVermilion)
                                                .frame(width: 17, height: 17)
                                                .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(palette.line, lineWidth: 0.8))
                                        }
                                        .buttonStyle(OrchardPressScaleStyle())
                                        .help("删除此子任务")
                                    }
                                }
                                .padding(.leading, 22)
                                .padding(.trailing, 6)
                                .padding(.vertical, 2)
                                .background(
                                    subHovered ? palette.trayBg.opacity(0.55) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                )
                                .onHover { h in
                                    hoveredSubtaskID = h ? sub.id : (hoveredSubtaskID == sub.id ? nil : hoveredSubtaskID)
                                }
                            }
                        }
                    }

                    HStack(spacing: 5) {
                        OrchardTextField(
                            "添加子任务，按回车确认…",
                            text: $newSubtaskTitle,
                            icon: "plus",
                            compact: true,
                            palette: palette
                        ) {
                            let t = newSubtaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !t.isEmpty else { return }
                            HapticsEngine.tick()
                            onAddSubtask(t)
                            newSubtaskTitle = ""
                        }
                    }
                    .padding(.leading, 22)
                    .padding(.trailing, 6)
                    .padding(.bottom, 6)
                }
                .clipped()
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // 扁平底部分割细线（与标题左缘对齐，彻底告别卡片套卡片）
            Rectangle()
                .fill(palette.line.opacity(0.75))
                .frame(height: 1)
                .padding(.leading, 30)
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(
                    isBatchSelected
                        ? palette.brandSoft.opacity(0.72)
                        : (isHighlighted
                            ? palette.brandSoft
                            : (isHovered ? palette.trayBg.opacity(0.72) : Color.clear))
                )
        )
        .opacity(dragSession?.draggingTask?.id == task.id ? 0.42 : 1.0)
        .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isHovered)
        .onHover { h in isHovered = h }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                availableTags: availableTags,
                palette: palette,
                timeZone: timeZone,
                todayYMD: todayYMD,
                chainMembers: chainMembersProvider?() ?? [],
                onAiDecompose: onAiDecompose,
                onCommitDecomposedSteps: { steps in
                    onCommitDecomposedSteps?(steps)
                    showEditPopover = false
                },
                onPinAsCountdown: onPinAsCountdown.map { action in
                    { nextTitle, nextNotes, nextListID in
                        action(nextTitle, nextNotes, nextListID)
                        showEditPopover = false
                    }
                },
                onAppendChainContinuation: onAppendChainContinuation.map { action in
                    { nextTitle in
                        action(nextTitle)
                        showEditPopover = false
                    }
                },
                onUnlinkChain: onUnlinkChain.map { action in
                    {
                        action()
                        showEditPopover = false
                    }
                },
                onApplyServePreset: onApplyServePreset.map { action in
                    { preset in
                        action(preset)
                        showEditPopover = false
                    }
                },
                onSaveDetailed: onSaveDetailedEdit.map { action in
                    { submission in
                        action(submission)
                        showEditPopover = false
                    }
                },
                onSave: { title, notes, prio, nextListID in
                    onSaveEdit(title, notes, prio, nextListID)
                    showEditPopover = false
                },
                onReschedule: { offset in
                    onReschedule(offset)
                    showEditPopover = false
                },
                onErase: {
                    showEditPopover = false
                    onEraseDelete()
                },
                onCancel: {
                    showEditPopover = false
                }
            )
        }
        .orchardContextPopover(palette: palette) { dismiss in
            buildActionPopoverContent(dismiss: dismiss)
        }
    }
}

// MARK: - 3. 全图形化内联任务新建 / 编辑弹窗 `TaskEditPopoverView`（全定制宣纸日历/时辰控件 + 未保存保护 + 两步确认删除）

public struct TaskEditPopoverView: View {
    public let task: TaskItem
    public let lists: [TaskList]
    public var availableTags: [TaskTag] = []
    public let palette: OrchardPalette
    public var timeZone: TimeZone = .current
    public var todayYMD: String = ""
    public var isCreateMode: Bool = false
    public var chainMembers: [TaskItem] = []
    public let onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    public let onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    public let onPinAsCountdown: ((String, String, Int?) -> Void)?
    public var onAppendChainContinuation: ((String) -> Void)?
    public var onUnlinkChain: (() -> Void)?
    public var onApplyServePreset: ((TennisServePreset) -> Void)?
    public var onSaveDetailed: ((TaskDetailedEditSubmission) -> Void)?
    public let onSave: (String, String, Int, Int?) -> Void
    public let onReschedule: (Int) -> Void
    public let onErase: () -> Void
    public let onCancel: () -> Void

    @ViewState private var title: String
    @ViewState private var notes: String
    @ViewState private var priority: Int
    @ViewState private var selectedListID: Int?
    @ViewState private var hasDate: Bool
    @ViewState private var pickedDate: Date
    @ViewState private var hasDeadline: Bool
    @ViewState private var pickedDeadlineDate: Date
    @ViewState private var hasTime: Bool
    @ViewState private var pickedTime: Date
    @ViewState private var hasReminder: Bool
    @ViewState private var recurChoice: String
    @ViewState private var tagNames: [String]
    @ViewState private var newTagInput: String = ""
    @ViewState private var draftSubtasks: [String] = []
    @ViewState private var newDraftSubtaskInput: String = ""
    @ViewState private var initialTagNames: [String]
    @ViewState private var initialRecurChoice: String
    @ViewState private var initialHasDate: Bool
    @ViewState private var initialDateYMD: String
    @ViewState private var initialHasDeadline: Bool
    @ViewState private var initialDeadlineYMD: String
    @ViewState private var initialHasTime: Bool
    @ViewState private var initialHour: Int
    @ViewState private var initialMinute: Int
    @ViewState private var initialHasReminder: Bool
    @ViewState private var showChainSection: Bool
    @ViewState private var confirmDiscard: Bool = false
    @ViewState private var confirmDelete: Bool = false
    @ViewState private var isDecomposing: Bool = false
    @ViewState private var decomposeFeedback: String? = nil
    @ViewState private var decomposedSteps: [DecomposeStepItem] = []
    @ViewState private var chainAppendTitle: String = ""

    public init(
        task: TaskItem,
        lists: [TaskList],
        availableTags: [TaskTag] = [],
        palette: OrchardPalette,
        timeZone: TimeZone = .current,
        todayYMD: String = "",
        isCreateMode: Bool = false,
        chainMembers: [TaskItem] = [],
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        onAppendChainContinuation: ((String) -> Void)? = nil,
        onUnlinkChain: (() -> Void)? = nil,
        onApplyServePreset: ((TennisServePreset) -> Void)? = nil,
        onSaveDetailed: ((TaskDetailedEditSubmission) -> Void)? = nil,
        onSave: @escaping (String, String, Int, Int?) -> Void = { _, _, _, _ in },
        onReschedule: @escaping (Int) -> Void = { _ in },
        onErase: @escaping () -> Void = {},
        onCancel: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.availableTags = availableTags
        self.palette = palette
        self.timeZone = timeZone
        let fallbackToday = todayYMD.isEmpty ? TimeZoneHelper.wallParts(of: Date(), in: timeZone).ymd : todayYMD
        self.todayYMD = fallbackToday
        self.isCreateMode = isCreateMode
        self.chainMembers = chainMembers
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
        self.onAppendChainContinuation = onAppendChainContinuation
        self.onUnlinkChain = onUnlinkChain
        self.onApplyServePreset = onApplyServePreset
        self.onSaveDetailed = onSaveDetailed
        self.onSave = onSave
        self.onReschedule = onReschedule
        self.onErase = onErase
        self.onCancel = onCancel
        self._title = ViewState(initialValue: task.title)
        self._notes = ViewState(initialValue: task.notes)
        self._priority = ViewState(initialValue: task.priority)
        self._selectedListID = ViewState(initialValue: task.list_id)

        var initHasDate = false
        var initYMD = fallbackToday
        var initHasTime = false
        var initH = 9
        var initM = 0
        if let eff = task.effectiveISO, let dt = TimeZoneHelper.parseISO(eff, defaultTimeZone: timeZone) {
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            initHasDate = true
            initYMD = wp.ymd
            if !(wp.hour == 0 && wp.minute == 0) {
                initHasTime = true
                initH = wp.hour
                initM = wp.minute
            }
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let parsedYMD = TimeZoneHelper.parseYMD(initYMD) ?? (2026, 12, 26)
        let initDateVal = cal.date(from: DateComponents(year: parsedYMD.0, month: parsedYMD.1, day: parsedYMD.2, hour: 12)) ?? Date()
        let initTimeVal = cal.date(from: DateComponents(year: parsedYMD.0, month: parsedYMD.1, day: parsedYMD.2, hour: initH, minute: initM)) ?? Date()

        var initHasDue = false
        var initDueYMD = initYMD
        if task.recur == nil,
           let pYMD = TimeZoneHelper.ymd(of: task.plan_at, in: timeZone),
           let dYMD = TimeZoneHelper.ymd(of: task.due_at, in: timeZone),
           pYMD != dYMD {
            initHasDue = true
            initDueYMD = dYMD
        }
        let parsedDue = TimeZoneHelper.parseYMD(initDueYMD) ?? parsedYMD
        let initDueVal = cal.date(from: DateComponents(year: parsedDue.0, month: parsedDue.1, day: parsedDue.2, hour: 12)) ?? initDateVal
        let initTags = task.tags.map(\.name)
        let initRem = (task.reminder_at != nil)

        let initRec: String = {
            guard let r = task.recur else { return "none" }
            switch r.freq {
            case .daily:
                if r.calendarPolicy == .cn_workday && r.interval == 1 { return "legal_workday" }
                return r.interval == 1 ? "daily" : "keep_custom"
            case .weekly:
                let days = Set(r.byWeekday ?? [])
                if days == Set([1, 2, 3, 4, 5]) && r.interval == 1 { return "weekday" }
                if days.count <= 1 && r.interval == 1 { return "weekly" }
                return "keep_custom"
            case .monthly:
                return (r.nthWeekday == nil && r.interval == 1) ? "monthly" : "keep_custom"
            case .yearly:
                return "keep_custom"
            }
        }()

        self._hasDate = ViewState(initialValue: initHasDate)
        self._pickedDate = ViewState(initialValue: initDateVal)
        self._hasDeadline = ViewState(initialValue: initHasDue)
        self._pickedDeadlineDate = ViewState(initialValue: initDueVal)
        self._hasTime = ViewState(initialValue: initHasTime)
        self._pickedTime = ViewState(initialValue: initTimeVal)
        self._hasReminder = ViewState(initialValue: initRem)
        self._recurChoice = ViewState(initialValue: initRec)
        self._tagNames = ViewState(initialValue: initTags)
        self._initialTagNames = ViewState(initialValue: initTags)
        self._initialRecurChoice = ViewState(initialValue: initRec)
        self._initialHasDate = ViewState(initialValue: initHasDate)
        self._initialDateYMD = ViewState(initialValue: initYMD)
        self._initialHasDeadline = ViewState(initialValue: initHasDue)
        self._initialDeadlineYMD = ViewState(initialValue: initDueYMD)
        self._initialHasTime = ViewState(initialValue: initHasTime)
        self._initialHour = ViewState(initialValue: initH)
        self._initialMinute = ViewState(initialValue: initM)
        self._initialHasReminder = ViewState(initialValue: initRem)
        self._showChainSection = ViewState(initialValue: task.chain != nil)
    }

    private var selectedListObject: TaskList? {
        guard let lid = selectedListID else { return nil }
        return lists.first(where: { $0.id == lid })
    }

    private var currentPickedYMD: String {
        TimeZoneHelper.wallParts(of: pickedDate, in: timeZone).ymd
    }

    private var currentPickedDeadlineYMD: String {
        TimeZoneHelper.wallParts(of: pickedDeadlineDate, in: timeZone).ymd
    }

    private var currentPickedHM: (hour: Int, minute: Int) {
        let wp = TimeZoneHelper.wallParts(of: pickedTime, in: timeZone)
        return (wp.hour, wp.minute)
    }

    private var isScheduleDirty: Bool {
        guard onSaveDetailed != nil else { return false }
        if tagNames != initialTagNames || !draftSubtasks.isEmpty { return true }
        if hasDate != initialHasDate { return true }
        if hasDate {
            if currentPickedYMD != initialDateYMD { return true }
            if hasDeadline != initialHasDeadline { return true }
            if hasDeadline && currentPickedDeadlineYMD != initialDeadlineYMD { return true }
            if hasTime != initialHasTime { return true }
            if hasTime && (currentPickedHM.hour != initialHour || currentPickedHM.minute != initialMinute) { return true }
            if hasReminder != initialHasReminder { return true }
            if recurChoice != initialRecurChoice { return true }
        }
        return false
    }

    private var isDirty: Bool {
        title != task.title || notes != task.notes || priority != task.priority || selectedListID != task.list_id || isScheduleDirty
    }

    private func commitFullSave() -> Bool {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if let saveDetailed = onSaveDetailed {
            let hm = currentPickedHM
            let effectiveRecurChoice: String? = (recurChoice == "keep_custom") ? nil : recurChoice
            let effectiveDueYMD: String? = {
                guard hasDate && recurChoice == "none" else { return nil }
                return hasDeadline ? currentPickedDeadlineYMD : (initialHasDeadline ? "" : nil)
            }()
            saveDetailed(TaskDetailedEditSubmission(
                title: clean,
                notes: notes,
                priority: priority,
                listID: selectedListID,
                hasDate: hasDate,
                dateYMD: currentPickedYMD,
                dueDateYMD: effectiveDueYMD,
                hasTime: hasTime,
                hour: hm.hour,
                minute: hm.minute,
                hasReminder: hasReminder,
                recurChoice: effectiveRecurChoice,
                tagNames: tagNames,
                subtaskTitles: draftSubtasks
            ))
        } else {
            onSave(clean, notes, priority, selectedListID)
        }
        return true
    }

    @discardableResult
    private func saveDraftIfDirty() -> Bool {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if isDirty {
            return commitFullSave()
        }
        return true
    }

    private func requestCloseWithGuard() {
        // 防键盘按住连发跳过二次确认（严守 `AGENTS.md` `ignoreKeyRepeat`）
        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true {
            return
        }
        if isDirty && !confirmDiscard {
            HapticsEngine.tick()
            confirmDiscard = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                confirmDiscard = false
            }
        } else {
            confirmDiscard = false
            onCancel()
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 顶部宋韵眉栏与未保存保护二次确认关闭钮
            HStack {
                Text(isCreateMode ? "新建待办" : "编辑任务")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(palette.ink)
                Spacer()
                if isDirty && confirmDiscard {
                    Button {
                        requestCloseWithGuard()
                    } label: {
                        Text("放弃修改")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.onSeal)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(palette.sealVermilion, in: Capsule())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                } else {
                    OrchardCloseButton(palette: palette) {
                        requestCloseWithGuard()
                    }
                }
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
            OrchardTextField(
                "任务标题",
                text: $title,
                fontSize: 12.5,
                fontWeight: .semibold,
                palette: palette,
                onSubmit: { _ = commitFullSave() }
            )
            .onChange(of: title) { _, _ in confirmDiscard = false }

            OrchardTextArea(
                "备注（可选）",
                text: $notes,
                lineLimit: 2...3,
                palette: palette
            )
            .onChange(of: notes) { _, _ in confirmDiscard = false }

            // 全体清单横向快选（收集箱空心小方 + 四果实色果标 + 自建圆角小方色块，严守 `AGENTS.md`）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    let inboxActive = (selectedListID == nil)
                    Button {
                        HapticsEngine.tick()
                        selectedListID = nil
                        confirmDiscard = false
                    } label: {
                        HStack(spacing: 3.5) {
                            RoundedRectangle(cornerRadius: 2.2)
                                .strokeBorder(palette.inkSoft, lineWidth: 1.2)
                                .frame(width: 10, height: 10)
                            Text("收集箱")
                                .font(.system(size: 10.5, weight: inboxActive ? .bold : .regular))
                                .foregroundStyle(palette.ink)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(inboxActive ? palette.cardRaised : palette.trayBg)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(inboxActive ? palette.inkSoft : palette.line, lineWidth: 1)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())

                    ForEach(lists.filter { $0.kind != .lemon }) { lst in
                        let active = (selectedListID == lst.id)
                        let customCol = Color(hex: lst.color)
                        Button {
                            HapticsEngine.tick()
                            selectedListID = lst.id
                            confirmDiscard = false
                        } label: {
                            HStack(spacing: 3.5) {
                                if let fk = lst.kind.fruit {
                                    FruitEmblemCanvas(kind: fk, size: 13, mode: .flat, solo: true, palette: palette)
                                } else {
                                    RoundedRectangle(cornerRadius: 2.5)
                                        .fill(customCol)
                                        .frame(width: 10, height: 10)
                                }
                                Text(lst.shortName)
                                    .font(.system(size: 10.5, weight: active ? .bold : .regular))
                                    .foregroundStyle(palette.ink)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        active
                                            ? (lst.kind.fruit.map { palette.fruitTone($0) } ?? customCol.opacity(palette.isDark ? 0.24 : 0.14))
                                            : palette.trayBg
                                    )
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        active
                                            ? (lst.kind.fruit.map { palette.fruitCat($0) } ?? customCol)
                                            : palette.line,
                                        lineWidth: 1
                                    )
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                    }
                }
            }

            // 优先级（选中的「平常」用墨色细线，「要紧」用朱砂掺墨，「急」用纯朱砂，严守 `AGENTS.md`）
            HStack(spacing: 6) {
                Text("优先级")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.inkSoft)
                ForEach([(0, "普通"), (1, "重要"), (2, "紧急")], id: \.0) { pVal, pLabel in
                    let sel = (priority == pVal)
                    let pColor: Color = (pVal >= 2) ? palette.sealVermilion : (pVal == 1 ? palette.priorityImportantInk : palette.ink)
                    Button {
                        HapticsEngine.tick()
                        priority = pVal
                        confirmDiscard = false
                    } label: {
                        Text(pLabel)
                            .font(.system(size: 10.5, weight: sel ? .bold : .medium))
                            .foregroundStyle(sel ? (pVal > 0 ? pColor : palette.ink) : palette.inkSoft)
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(
                                sel ? (pVal >= 2 ? palette.sealVermilion.opacity(0.14) : (pVal == 1 ? palette.priorityImportantInk.opacity(0.14) : palette.cardRaised)) : palette.trayBg,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(sel ? (pVal > 0 ? pColor : palette.ink) : palette.line, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }
                Spacer()
                if onSaveDetailed == nil && task.recur == nil {
                    OrchardButton("今天", variant: .secondaryPaper, compact: true, palette: palette) {
                        guard saveDraftIfDirty() else { return }
                        onReschedule(0)
                    }
                    OrchardButton("明天", variant: .secondaryPaper, compact: true, palette: palette) {
                        guard saveDraftIfDirty() else { return }
                        onReschedule(1)
                    }
                }
            }

            // 全图形化「日期 · 时间 · 提醒 · 重复」选择区（全定制生宣日历与十二时辰日晷，零系统 `DatePicker`）
            if onSaveDetailed != nil {
                VStack(alignment: .leading, spacing: 6.5) {
                    HStack(spacing: 5) {
                        Text("日期")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.inkSoft)

                        OrchardButton("今天", variant: .secondaryPaper, compact: true, palette: palette) {
                            setQuickEditDate(daysFromToday: 0)
                        }

                        OrchardButton("明天", variant: .secondaryPaper, compact: true, palette: palette) {
                            setQuickEditDate(daysFromToday: 1)
                        }

                        if hasDate {
                            OrchardDatePill(
                                selection: $pickedDate,
                                timeZone: timeZone,
                                todayYMD: todayYMD,
                                palette: palette
                            )
                            .onChange(of: pickedDate) { _, _ in confirmDiscard = false }

                            Button("清除") {
                                HapticsEngine.tick()
                                hasDate = false
                                hasDeadline = false
                                hasTime = false
                                hasReminder = false
                                recurChoice = "none"
                                confirmDiscard = false
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                        } else {
                            Button("选择日期…") {
                                setQuickEditDate(daysFromToday: 0)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.brand)
                        }
                        Spacer(minLength: 0)
                        if hasDate && recurChoice == "none" && !hasDeadline {
                            Button("+ 截止日") {
                                HapticsEngine.tick()
                                hasDeadline = true
                                pickedDeadlineDate = pickedDate
                                confirmDiscard = false
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                        }
                    }

                    if hasDate && recurChoice == "none" && hasDeadline {
                        HStack(spacing: 5) {
                            Text("截止")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.fruitCat(.lemon))
                            OrchardDatePill(
                                selection: $pickedDeadlineDate,
                                timeZone: timeZone,
                                todayYMD: todayYMD,
                                isDueAccent: true,
                                palette: palette
                            )
                            .onChange(of: pickedDeadlineDate) { _, _ in confirmDiscard = false }

                            Button("移除截止日") {
                                HapticsEngine.tick()
                                hasDeadline = false
                                confirmDiscard = false
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                            Spacer()
                        }
                    }

                    if hasDate {
                        HStack(spacing: 7) {
                            OrchardCheckbox("时间", isOn: $hasTime, fontSize: 10, palette: palette)
                                .onChange(of: hasTime) { _, _ in confirmDiscard = false }

                            if hasTime {
                                OrchardTimePill(
                                    selection: $pickedTime,
                                    timeZone: timeZone,
                                    palette: palette
                                )
                                .onChange(of: pickedTime) { _, _ in confirmDiscard = false }
                            }

                            OrchardCheckbox("提醒", isOn: $hasReminder, fontSize: 10, palette: palette)
                                .onChange(of: hasReminder) { _, _ in confirmDiscard = false }

                            Spacer(minLength: 2)

                            if task.parent_id == nil {
                                let recurItems: [OrchardDropdownPill<String>.Item] = {
                                    var base: [OrchardDropdownPill<String>.Item] = [
                                        .init(value: "none", label: "不重复"),
                                        .init(value: "daily", label: "每天"),
                                        .init(value: "weekday", label: "工作日"),
                                        .init(value: "legal_workday", label: "法定工作日"),
                                        .init(value: "weekly", label: "每周"),
                                        .init(value: "monthly", label: "每月")
                                    ]
                                    if initialRecurChoice == "keep_custom" {
                                        base.append(.init(value: "keep_custom", label: task.recur?.summaryLabel ?? "自定义重复"))
                                    }
                                    return base
                                }()
                                OrchardDropdownPill(
                                    selection: $recurChoice,
                                    items: recurItems,
                                    icon: "repeat",
                                    highlightWhenNonDefault: "none",
                                    accentFruit: .tennis,
                                    palette: palette
                                )
                                .onChange(of: recurChoice) { _, _ in confirmDiscard = false }
                            }
                        }
                    }
                }
                .padding(8)
                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: 0.85)
                )

                // `#标签` 圆角方签增删栏（抽屉内选中标签字色用墨色，本色只给描边和底色，严守 `AGENTS.md`）
                VStack(alignment: .leading, spacing: 5) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4.5) {
                            Text("标签")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkSoft)

                            ForEach(tagNames, id: \.self) { tName in
                                Button {
                                    HapticsEngine.tick()
                                    tagNames.removeAll { $0 == tName }
                                    confirmDiscard = false
                                } label: {
                                    HStack(spacing: 2.5) {
                                        Text("#\(tName)")
                                            .font(.system(size: 9.5, weight: .semibold))
                                        Image(systemName: "xmark")
                                            .font(.system(size: 7.5, weight: .bold))
                                    }
                                    .foregroundStyle(palette.ink)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .strokeBorder(palette.brand.opacity(0.48), lineWidth: 0.85)
                                    )
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                            }

                            ForEach(availableTags.filter { !tagNames.contains($0.name) }.prefix(5)) { sug in
                                Button("+#\(sug.name)") {
                                    HapticsEngine.tick()
                                    if tagNames.count < 10 {
                                        tagNames.append(sug.name)
                                        confirmDiscard = false
                                    }
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(palette.line, lineWidth: 0.8)
                                )
                            }

                            OrchardTextField(
                                "+ 新标签",
                                text: $newTagInput,
                                compact: true,
                                palette: palette
                            ) {
                                let cleanTag = newTagInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                    .replacingOccurrences(of: "#", with: "")
                                if !cleanTag.isEmpty && !tagNames.contains(cleanTag) && tagNames.count < 10 {
                                    tagNames.append(String(cleanTag.prefix(20)))
                                    confirmDiscard = false
                                }
                                newTagInput = ""
                            }
                            .frame(width: 104)
                        }
                    }

                    // 新建态初始子步骤（竖竹签串线稿果标 / 素圈，绝不用孤立灰圆点，严守 `AGENTS.md`）
                    if isCreateMode {
                        if !draftSubtasks.isEmpty {
                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(palette.stickCore)
                                    .frame(width: 2)
                                    .padding(.leading, 6)
                                    .padding(.vertical, 3)

                                VStack(alignment: .leading, spacing: 3) {
                                    ForEach(Array(draftSubtasks.enumerated()), id: \.offset) { idx, sub in
                                        HStack(spacing: 5.5) {
                                            if let fk = selectedListObject?.kind.fruit {
                                                FruitEmblemCanvas(kind: fk, size: 13, mode: .line, solo: true, tiny: true, palette: palette)
                                            } else {
                                                PlainRingOrStampView(size: 12, isDone: false, customColorHex: selectedListObject?.color, palette: palette)
                                            }
                                            Text(sub)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(palette.ink)
                                                .lineLimit(1)
                                            Spacer()
                                            Button {
                                                HapticsEngine.tick()
                                                draftSubtasks.remove(at: idx)
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 8, weight: .bold))
                                                    .foregroundStyle(palette.inkSoft)
                                                    .frame(width: 15, height: 15)
                                                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 3.5))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        OrchardTextField(
                            "添加子任务，按回车确认…",
                            text: $newDraftSubtaskInput,
                            icon: "plus",
                            compact: true,
                            palette: palette
                        ) {
                            let st = newDraftSubtaskInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !st.isEmpty {
                                HapticsEngine.tick()
                                draftSubtasks.append(st)
                                newDraftSubtaskInput = ""
                            }
                        }
                    }
                }
            }

            // AI 子任务拆解与置顶倒数日快捷栏
            if onAiDecompose != nil || onPinAsCountdown != nil {
                HStack(spacing: 6) {
                    if let decompose = onAiDecompose {
                        OrchardButton(
                            isDecomposing ? "拆解中…" : "AI 拆分子任务",
                            systemImage: "sparkles",
                            variant: .subtleTint,
                            compact: true,
                            isLoading: isDecomposing,
                            isDisabled: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            palette: palette
                        ) {
                            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            isDecomposing = true
                            decomposeFeedback = nil
                            Task { @MainActor in
                                let steps = await decompose(clean, notes)
                                decomposedSteps = steps
                                if steps.isEmpty {
                                    decomposeFeedback = "未能拆分出更多步骤，可在设置中配置 AI 模型"
                                }
                                isDecomposing = false
                            }
                        }
                    }

                    if let pinCD = onPinAsCountdown {
                        OrchardButton(
                            "设为倒数日",
                            systemImage: "pin.fill",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            guard saveDraftIfDirty() else { return }
                            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            pinCD(clean, notes, selectedListID)
                        }
                    }

                    Spacer()

                    if onAppendChainContinuation != nil && task.parent_id == nil {
                        Button {
                            HapticsEngine.tick()
                            withAnimation(.easeInOut(duration: 0.16)) {
                                showChainSection.toggle()
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Text(task.chain != nil ? "顺序任务 \(task.chain!.pos)/\(task.chain!.total)" : "+ 后续任务")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Image(systemName: showChainSection ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .foregroundStyle(palette.inkSoft)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let msg = decomposeFeedback {
                Text(msg)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
            }

            if !decomposedSteps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach($decomposedSteps) { $step in
                        HStack(spacing: 6) {
                            OrchardCheckbox(isOn: $step.selected, palette: palette)
                            Text(step.title)
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            Spacer()
                            if let d = step.durationMin {
                                Text("\(d)分")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        OrchardButton(
                            "添加为子任务（\(decomposedSteps.filter(\.selected).count)）",
                            variant: .primaryVermilion,
                            compact: true,
                            isDisabled: decomposedSteps.filter(\.selected).isEmpty,
                            palette: palette
                        ) {
                            guard saveDraftIfDirty() else { return }
                            onCommitDecomposedSteps?(decomposedSteps)
                        }
                    }
                }
                .padding(7)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
            }

            // 关联后续任务（严格遵守 `AGENTS.md`：新任务永远接在链的最后一颗后面，不在链尾时按钮叫「接到链尾」且操作前自动保存）
            if showChainSection, let appendChain = onAppendChainContinuation, task.parent_id == nil {
                let tailTask = chainMembers.last ?? task
                let isAtTail = (task.chain == nil || tailTask.realTaskID == task.realTaskID)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(task.chain != nil ? "顺序任务 · 第 \(task.chain!.pos)/\(task.chain!.total) 项" : "此任务完成后接着做的下一项")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                        Spacer()
                        if task.chain != nil, let unlink = onUnlinkChain {
                            Button("取消顺序关联") {
                                guard saveDraftIfDirty() else { return }
                                unlink()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                        }
                    }
                    HStack(spacing: 5) {
                        OrchardTextField(
                            isAtTail ? "下一项任务标题…" : "追加在「\(tailTask.title)」之后…",
                            text: $chainAppendTitle,
                            compact: true,
                            palette: palette
                        ) {
                            let cleanNext = chainAppendTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanNext.isEmpty, saveDraftIfDirty() else { return }
                            chainAppendTitle = ""
                            appendChain(cleanNext)
                        }

                        OrchardButton(
                            isAtTail ? "添加下一步" : "接到链尾",
                            variant: .secondaryPaper,
                            compact: true,
                            isDisabled: chainAppendTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            palette: palette
                        ) {
                            let cleanNext = chainAppendTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanNext.isEmpty, saveDraftIfDirty() else { return }
                            chainAppendTitle = ""
                            appendChain(cleanNext)
                        }
                        .help("新任务将排在最后一项「\(tailTask.title)」之后")
                    }
                }
                .padding(6.5)
                .background(palette.trayBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 0.8))
            }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxHeight: 452)

            // 底部栏：编辑态墨灰素钮首次进入确认才变朱砂（防连发）；新建态对称宣纸「取消」+ 朱砂「创建待办」
            HStack(spacing: 8) {
                if !isCreateMode {
                    Button {
                        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true {
                            return
                        }
                        if !confirmDelete {
                            HapticsEngine.tick()
                            confirmDelete = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmDelete = false
                            }
                        } else {
                            confirmDelete = false
                            HapticsEngine.snap()
                            onErase()
                        }
                    } label: {
                        Text(confirmDelete ? "确认删除" : "删除任务")
                            .font(.system(size: 10.5, weight: confirmDelete ? .bold : .semibold))
                            .foregroundStyle(confirmDelete ? palette.onSeal : palette.inkSoft)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(confirmDelete ? palette.sealVermilion : palette.card, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(confirmDelete ? Color.clear : palette.line, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                } else {
                    OrchardButton("取消", variant: .secondaryPaper, compact: true, palette: palette) {
                        onCancel()
                    }
                }

                if isDirty && confirmDiscard {
                    Text("再按 Esc 放弃")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                        .lineLimit(1)
                }

                Spacer()

                OrchardButton(
                    isCreateMode ? "创建待办" : "保存修改",
                    variant: .primaryVermilion,
                    compact: true,
                    isDisabled: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    palette: palette
                ) {
                    _ = commitFullSave()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .frame(width: 320, alignment: .leading)
        .clipped()
        .orchardPopoverChrome(palette: palette)
        .interactiveDismissDisabled(isDirty && !confirmDiscard)
        .onExitCommand {
            requestCloseWithGuard()
        }
    }

    private func setQuickEditDate(daysFromToday: Int) {
        hasDate = true
        confirmDiscard = false
        let targetYMD = TimeZoneHelper.shiftYMD(todayYMD, days: daysFromToday)
        if let (y, m, d) = TimeZoneHelper.parseYMD(targetYMD) {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            if let dt = cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) {
                pickedDate = dt
            }
        }
    }
}
