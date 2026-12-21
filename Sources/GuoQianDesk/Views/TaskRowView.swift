import AppKit
import GuoQianDeskCore
import SwiftUI

/// 四果任务行 + 竖竹签子任务串展开 + 柠檬逾期晕染与「酸 N 天」小标 + 内联二次确认保护编辑弹窗。
public struct TaskRowView: View {
    public let task: TaskItem
    public let subtasks: [TaskItem]
    public let isSubtasksExpanded: Bool
    public let isSubtasksRecentlyCleared: Bool
    public let isHighlighted: Bool
    public let todayYMD: String
    public let timeZone: TimeZone
    public let lists: [TaskList]
    public let palette: OrchardPalette
    public var dragSession: StickerDragSession?
    public var onEndDragSession: (() -> Void)?
    public var onInkBloom: (() -> Void)?
    public var onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    public var onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    public var onPinAsCountdown: ((String, String, Int?) -> Void)?
    public let onToggleComplete: (TaskItem) -> Void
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
    @ViewState private var newSubtaskTitle: String = ""
    @ViewState private var brushSlashAt: Date? = nil
    @ViewState private var fruitBurstAt: Date? = nil
    @ViewState private var isPressingCard: Bool = false
    @ViewState private var squeezeTremorX: CGFloat = 0
    @ViewState private var pendingCompleteLock: Bool = false

    public init(
        task: TaskItem,
        subtasks: [TaskItem],
        isSubtasksExpanded: Bool,
        isSubtasksRecentlyCleared: Bool = false,
        isHighlighted: Bool = false,
        todayYMD: String,
        timeZone: TimeZone,
        lists: [TaskList],
        palette: OrchardPalette,
        dragSession: StickerDragSession? = nil,
        onEndDragSession: (() -> Void)? = nil,
        onInkBloom: (() -> Void)? = nil,
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        onToggleComplete: @escaping (TaskItem) -> Void,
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
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.lists = lists
        self.palette = palette
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onInkBloom = onInkBloom
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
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

    private var isFreshMorningBread: Bool {
        guard task.status == .pending,
              task.fruitKind == .bread,
              let iso = task.effectiveISO,
              let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else {
            return false
        }
        let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
        return wp.hour >= 5 && wp.hour < 12
    }

    private func triggerTwoStageCompletion() {
        guard !task.virtualOccurrence, !pendingCompleteLock else { return }
        HapticsEngine.stamp()
        onInkBloom?()

        let isDone = (task.status == .done)
        if isDone || reduceMotion {
            withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.68)) {
                onToggleComplete(task)
            }
            return
        }

        pendingCompleteLock = true
        let stampNow = Date()
        brushSlashAt = stampNow
        fruitBurstAt = stampNow
        withAnimation(.easeOut(duration: 0.09)) {
            isPressingCard = true
        }

        // 柠檬或逾期 >=3 天触发高频鲜榨微颤
        if overdueDays >= 3 || task.fruitKind == .lemon {
            Task { @MainActor in
                for dx: CGFloat in [-2.6, 2.6, -1.8, 1.4, 0] {
                    withAnimation(.linear(duration: 0.032)) {
                        squeezeTremorX = dx
                    }
                    try? await Task.sleep(nanoseconds: 34_000_000)
                }
            }
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 115_000_000)
            withAnimation(.spring(response: 0.30, dampingFraction: 0.66)) {
                isPressingCard = false
                onToggleComplete(task)
            }
            try? await Task.sleep(nanoseconds: 560_000_000)
            brushSlashAt = nil
            fruitBurstAt = nil
            pendingCompleteLock = false
        }
    }

    public var body: some View {
        let isDone = (task.status == .done)
        let isSyntheticLog = task.isSyntheticCompletionRow
        let sourAlpha = min(0.30, Double(overdueDays) * 0.045)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // 1. 左侧果子勾选钮（线稿未做 / 实色做完；无果任务做完手盖墨印；未来虚拟循环实例禁用勾选）
                Button {
                    triggerTwoStageCompletion()
                } label: {
                    ZStack {
                        if let fruit = task.fruitKind {
                            FruitEmblemCanvas(
                                kind: fruit,
                                size: 21,
                                mode: (isDone || pendingCompleteLock) ? .flat : .line,
                                solo: true,
                                palette: palette
                            )
                        } else {
                            PlainRingOrStampView(
                                size: 20,
                                isDone: isDone || pendingCompleteLock,
                                customColorHex: task.list?.color,
                                palette: palette
                            )
                        }
                    }
                    .scaleEffect(pendingCompleteLock ? 1.14 : 1.0)
                    .opacity(task.virtualOccurrence ? 0.48 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(task.virtualOccurrence || pendingCompleteLock)
                .help(task.virtualOccurrence ? "未来循环实例不可提前勾选" : (isDone ? "点击撤回此次完成" : "点击完成点亮果子"))

                // 2. 标题（叠加毛笔飞白划销层）+ 子任务迷你竹签串 / 网球连打 / 面包新鲜出炉徽标
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(task.title)
                            .font(.system(size: 12.5, weight: isDone ? .regular : .medium))
                            .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                            .strikethrough(isDone, color: palette.inkFaint)
                            .lineLimit(1)
                            .overlay(
                                CalligraphicBrushSlashOverlay(
                                    startedAt: brushSlashAt,
                                    inkColor: palette.ink
                                )
                            )

                        if isFreshMorningBread {
                            Text("新鲜出炉")
                                .font(.system(size: 8.5, weight: .bold, design: .serif))
                                .foregroundStyle(palette.fruitCat(.bread))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(palette.fruitTone(.bread), in: RoundedRectangle(cornerRadius: 3.5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3.5)
                                        .strokeBorder(palette.fruitCat(.bread).opacity(0.35), lineWidth: 0.7)
                                )
                        }

                        if task.subtasks.total > 0 && !isSyntheticLog {
                            Button {
                                HapticsEngine.tick()
                                withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.80)) {
                                    onToggleExpandSubtasks()
                                }
                            } label: {
                                MiniSubtaskSkewerBadge(
                                    done: task.subtasks.done,
                                    total: task.subtasks.total,
                                    fruit: task.fruitKind ?? .tanghulu,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        if let streak = task.streak, streak > 0 {
                            if task.fruitKind == .bread {
                                BreadToastRackBadge(streak: streak, palette: palette)
                            } else if task.fruitKind == .tennis || task.recur != nil {
                                TennisRallyBadge(streak: streak, palette: palette)
                            }
                        }
                    }

                    if !task.tags.isEmpty || task.recur != nil || isSyntheticLog {
                        HStack(spacing: 4) {
                            if isSyntheticLog {
                                Text("今日已打卡")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                            } else if let r = task.recur {
                                Text(r.summaryLabel)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.fruitCat(.tennis))
                            }
                            ForEach(task.tags.prefix(2)) { tag in
                                Text("#\(tag.name)")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isSyntheticLog else { return }
                    showEditPopover = true
                }

                Spacer(minLength: 4)

                // 3. 行尾：悬停快捷工具（含物理钟摆拖入日历握把）或优先级朱印 + 逾期柠檬酸度标
                if isHovered && !isDone && !isSyntheticLog {
                    HStack(spacing: 3) {
                        if task.recur == nil && !task.virtualOccurrence, let ds = dragSession {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.brand)
                                .frame(width: 20, height: 20)
                                .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5))
                                .gesture(
                                    DragGesture(minimumDistance: 3, coordinateSpace: .named("StickerCardSpace"))
                                        .onChanged { g in
                                            ds.beginOrUpdateDrag(task: task, locationInCard: g.location)
                                        }
                                        .onEnded { _ in
                                            onEndDragSession?()
                                        }
                                )
                                .help("按住拖入上方日历格或十二时辰光轴排期")
                        }

                        Button {
                            HapticsEngine.tick()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.80)) {
                                onToggleExpandSubtasks()
                            }
                        } label: {
                            Image(systemName: "list.bullet.indent")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .frame(width: 20, height: 20)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("展开/添加子任务竹签串")

                        Button {
                            showEditPopover = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .frame(width: 20, height: 20)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("编辑或用软胶橡皮擦抹去")
                    }
                } else {
                    HStack(spacing: 4) {
                        if task.priority >= 2 && !isDone {
                            Text("急")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.brand)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 0.8)
                                .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 3.5))
                        } else if task.priority == 1 && !isDone {
                            Text("要紧")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.brand.opacity(0.85))
                        }

                        if let info = dueInfo {
                            if info.overdueDays >= 3 {
                                LemonAcidityDotsBadge(overdueDays: info.overdueDays, palette: palette)
                            }
                            if info.overdueDays >= 7 {
                                Text("酸 \(info.overdueDays) 天")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.fruitCat(.lemon))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(palette.fruitTone(.lemon), in: RoundedRectangle(cornerRadius: 3.5))
                            } else {
                                Text(info.text)
                                    .font(.system(size: 10.5, weight: info.overdueDays > 0 ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(info.overdueDays > 0 ? palette.fruitCat(.lemon) : palette.inkFaint)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            // 4. 竖竹签子任务串展开区（全满瞬间整串上提 -5pt 回弹并落「收」字微印）
            if isSubtasksExpanded && !isSyntheticLog {
                let allSubtasksDone = !subtasks.isEmpty && subtasks.allSatisfy { $0.status == .done }
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .bottomLeading) {
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(palette.stickCore)
                                .frame(width: 2)
                                .padding(.leading, 18)
                                .padding(.vertical, 3)

                            VStack(alignment: .leading, spacing: 3) {
                                ForEach(subtasks) { sub in
                                    HStack(spacing: 7) {
                                        Button {
                                            HapticsEngine.tick()
                                            onToggleComplete(sub)
                                        } label: {
                                            if let fk = sub.fruitKind ?? task.fruitKind {
                                                FruitEmblemCanvas(
                                                    kind: fk,
                                                    size: 15,
                                                    mode: sub.status == .done ? .flat : .line,
                                                    solo: true,
                                                    tiny: true,
                                                    palette: palette
                                                )
                                            } else {
                                                PlainRingOrStampView(
                                                    size: 14,
                                                    isDone: sub.status == .done,
                                                    customColorHex: sub.list?.color ?? task.list?.color,
                                                    palette: palette
                                                )
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Text(sub.title)
                                            .font(.system(size: 11.5, weight: .regular))
                                            .foregroundStyle(sub.status == .done ? palette.inkFaint : palette.inkSoft)
                                            .strikethrough(sub.status == .done, color: palette.inkFaint)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.leading, 11.5)
                                }
                            }
                        }

                        if allSubtasksDone || isSubtasksRecentlyCleared {
                            SubtaskSkewerClearedSealBadge(palette: palette)
                                .padding(.leading, 12)
                                .offset(y: 4)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .offset(y: (isSubtasksRecentlyCleared && !reduceMotion) ? -5 : 0)
                    .animation(.spring(response: 0.28, dampingFraction: 0.54), value: isSubtasksRecentlyCleared)

                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(task.fruitKind.map { palette.fruitCat($0) } ?? palette.brand)
                        TextField("串入一颗子任务，回车添加…", text: $newSubtaskTitle)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(palette.ink)
                            .onSubmit {
                                let t = newSubtaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !t.isEmpty else { return }
                                HapticsEngine.tick()
                                onAddSubtask(t)
                                newSubtaskTitle = ""
                            }
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .padding(.bottom, 6)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .fill(
                        isHighlighted
                            ? palette.brandSoft
                            : palette.card.opacity(isDone ? 0.48 : (isHovered ? 0.95 : 0.78))
                    )
                if overdueDays > 0 && !isDone {
                    LinearGradient(
                        colors: [palette.fruitFill(.lemon).opacity(sourAlpha), .clear],
                        startPoint: .leading,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                }
            }
        )
        .overlay(
            FourFruitCompletionBurstOverlay(
                startedAt: fruitBurstAt,
                fruit: task.fruitKind,
                isOverdueLemon: overdueDays > 0,
                palette: palette
            )
            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(
                    isHighlighted
                        ? palette.brand
                        : (isHovered ? palette.lineStrong : palette.line.opacity(isDone ? 0.45 : 0.85)),
                    lineWidth: isHighlighted ? 1.3 : 1
                )
        )
        .scaleEffect(isPressingCard ? 0.975 : 1.0)
        .offset(x: squeezeTremorX)
        .opacity(dragSession?.draggingTask?.id == task.id ? 0.42 : 1.0)
        .rotationEffect(.degrees((overdueDays >= 7 && !isDone && !reduceMotion) ? -0.6 : 0))
        .onHover { h in isHovered = h }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                palette: palette,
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
        .contextMenu {
            if isSyntheticLog {
                Button("撤回此次完成打卡") { onToggleComplete(task) }
            } else {
                Button("编辑果签…") { showEditPopover = true }
                if task.recur == nil {
                    Button("改期至今天") { onReschedule(0) }
                    Button("顺延至明天") { onReschedule(1) }
                    Button("顺延至 7 天后") { onReschedule(7) }
                }
                Divider()
                Menu("移入清单") {
                    ForEach(lists) { lst in
                        Button(lst.shortName) { onMoveList(lst.id) }
                    }
                    Button("移回收集箱（无果篮）") { onMoveList(nil) }
                }
                Button("展开子任务串") { onToggleExpandSubtasks() }
                Button("设为此轮专注目标") { onFocusTask() }
                if let pinCD = onPinAsCountdown {
                    Button("设为置顶吉日倒数签") { pinCD(task.title, task.notes, task.list_id) }
                }
                Divider()
                Button("抹去任务（可摘回）", role: .destructive) { onEraseDelete() }
            }
        }
    }
}

/// 内联任务编辑小笺（完整实现 `AGENTS.md` 未保存改动二次确认保护、清单选择随草稿统一缓冲保存、防长按连击与 `saveThen` 自动先存后改期）。
struct TaskEditPopoverView: View {
    let task: TaskItem
    let lists: [TaskList]
    let palette: OrchardPalette
    let onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    let onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    let onPinAsCountdown: ((String, String, Int?) -> Void)?
    let onSave: (String, String, Int, Int?) -> Void
    let onReschedule: (Int) -> Void
    let onErase: () -> Void
    let onCancel: () -> Void

    @ViewState private var title: String
    @ViewState private var notes: String
    @ViewState private var priority: Int
    @ViewState private var selectedListID: Int?
    @ViewState private var confirmDiscard: Bool = false
    @ViewState private var isDecomposing: Bool = false
    @ViewState private var decomposedSteps: [DecomposeStepItem] = []

    init(
        task: TaskItem,
        lists: [TaskList],
        palette: OrchardPalette,
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        onSave: @escaping (String, String, Int, Int?) -> Void,
        onReschedule: @escaping (Int) -> Void,
        onErase: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.palette = palette
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
        self.onSave = onSave
        self.onReschedule = onReschedule
        self.onErase = onErase
        self.onCancel = onCancel
        self._title = ViewState(initialValue: task.title)
        self._notes = ViewState(initialValue: task.notes)
        self._priority = ViewState(initialValue: task.priority)
        self._selectedListID = ViewState(initialValue: task.list_id)
    }

    private var isDirty: Bool {
        title != task.title || notes != task.notes || priority != task.priority || selectedListID != task.list_id
    }

    /// 快捷改期、拆解或设为倒数签前，若存在未保存的标题/备注/优先级/清单改动先自动落库（`AGENTS.md` `saveThen`）
    private func saveDraftIfDirty() {
        guard isDirty else { return }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        onSave(clean, notes, priority, selectedListID)
    }

    private func requestCloseWithGuard() {
        // 防键盘按住连发跳过二次确认（遵守 `AGENTS.md` `ignoreKeyRepeat`）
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶部栏与二次确认关闭钮
            HStack {
                Text("编辑果签")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                Spacer()
                Button {
                    requestCloseWithGuard()
                } label: {
                    if isDirty && confirmDiscard {
                        Text("放弃修改")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.brand, in: Capsule())
                    } else {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.inkFaint)
                            .frame(width: 18, height: 18)
                    }
                }
                .buttonStyle(.plain)
                .help(isDirty ? "有未存修改，点击两次确认放弃" : "关闭")
            }

            TextField("任务标题", text: $title)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, weight: .medium))
                .onChange(of: title) { _, _ in confirmDiscard = false }

            TextField("手札备注（可选）", text: $notes, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))
                .onChange(of: notes) { _, _ in confirmDiscard = false }

            // 全体清单横向快选（含收集箱、四果实色果子与全部自建圆角小方色块，遵循 `AGENTS.md`）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    let inboxActive = (selectedListID == nil)
                    Button {
                        selectedListID = nil
                        confirmDiscard = false
                    } label: {
                        HStack(spacing: 3.5) {
                            RoundedRectangle(cornerRadius: 2.2)
                                .strokeBorder(palette.inkSoft, lineWidth: 1.2)
                                .frame(width: 10, height: 10)
                            Text("收集箱")
                                .font(.system(size: 10.5, weight: inboxActive ? .semibold : .regular))
                                .foregroundStyle(palette.ink)
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(inboxActive ? palette.trayBg : Color.secondary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(inboxActive ? palette.inkSoft : .clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    ForEach(lists) { lst in
                        let active = (selectedListID == lst.id)
                        Button {
                            selectedListID = lst.id
                            confirmDiscard = false
                        } label: {
                            HStack(spacing: 3.5) {
                                if let fk = lst.kind.fruit {
                                    // 标签位果子一律实色 flat（严守 `AGENTS.md`）
                                    FruitEmblemCanvas(kind: fk, size: 13, mode: .flat, solo: true, palette: palette)
                                } else {
                                    RoundedRectangle(cornerRadius: 2.5)
                                        .fill(Color(hex: lst.color))
                                        .frame(width: 10, height: 10)
                                }
                                Text(lst.shortName)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(palette.ink)
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(active ? palette.brandSoft : Color.secondary.opacity(0.08))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(active ? palette.brand.opacity(0.65) : .clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 火候优先级（选中的「平常」用墨色细线，不抢「急」的朱砂色，严守 `AGENTS.md`）+ 快捷改期
            HStack(spacing: 6) {
                ForEach([(0, "平常"), (1, "要紧"), (2, "急")], id: \.0) { pVal, pLabel in
                    let sel = (priority == pVal)
                    Button(pLabel) {
                        priority = pVal
                        confirmDiscard = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: sel ? .semibold : .regular))
                    .foregroundStyle(sel && pVal > 0 ? palette.brand : palette.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(sel ? (pVal > 0 ? palette.brand : palette.ink) : Color.secondary.opacity(0.3), lineWidth: 1)
                    )
                }
                Spacer()
                if task.recur == nil {
                    Button("今天") {
                        saveDraftIfDirty()
                        onReschedule(0)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("明天") {
                        saveDraftIfDirty()
                        onReschedule(1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            // v2.2.0 灵犀子任务拆解与置顶倒数签快捷栏
            if onAiDecompose != nil || onPinAsCountdown != nil {
                HStack(spacing: 6) {
                    if let decompose = onAiDecompose {
                        Button {
                            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            isDecomposing = true
                            Task { @MainActor in
                                decomposedSteps = await decompose(clean, notes)
                                isDecomposing = false
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(isDecomposing ? "拆解中…" : "灵犀拆解步骤")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(palette.brandSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(isDecomposing)
                    }

                    if let pinCD = onPinAsCountdown {
                        Button {
                            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            let finalTitle = clean.isEmpty ? task.title : clean
                            saveDraftIfDirty()
                            pinCD(finalTitle, notes, selectedListID)
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "pin.fill")
                                    .font(.system(size: 9))
                                Text("设为倒数签")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(palette.inkSoft)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(palette.trayBg, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }

            if !decomposedSteps.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach($decomposedSteps) { $step in
                        HStack(spacing: 5) {
                            Toggle("", isOn: $step.selected)
                                .labelsHidden()
                                .toggleStyle(.checkbox)
                                .controlSize(.mini)
                            Text(step.title)
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            Spacer()
                            if let d = step.durationMin {
                                Text("\(d)m")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button("添入子任务串（\(decomposedSteps.filter(\.selected).count)）") {
                            saveDraftIfDirty()
                            onCommitDecomposedSteps?(decomposedSteps)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.brand)
                        .controlSize(.mini)
                        .disabled(decomposedSteps.filter(\.selected).isEmpty)
                    }
                }
                .padding(7)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 1))
            }

            // 软胶橡皮擦掉屑软删胶囊
            EraserDeletePill(
                label: "滑动橡皮擦 · 抹去此条任务",
                doneLabel: "已抹去任务",
                palette: palette,
                height: 32,
                onErased: onErase
            )

            HStack {
                if isDirty && confirmDiscard {
                    Text("再按一次 Esc 或放弃修改以丢弃草稿")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.brand)
                        .lineLimit(1)
                }
                Spacer()
                Button("保存修改") {
                    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    onSave(clean, notes, priority, selectedListID)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(palette.brand)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 296)
        .interactiveDismissDisabled(isDirty && !confirmDiscard)
        .onExitCommand {
            requestCloseWithGuard()
        }
        .onAppear {
            NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil)
        }
        .onDisappear {
            NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil)
        }
    }
}
