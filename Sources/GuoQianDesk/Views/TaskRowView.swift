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
    public var isPendingSealPrompt: Bool = false
    public var isPendingServeSetup: Bool = false
    public let todayYMD: String
    public let timeZone: TimeZone
    public let lists: [TaskList]
    public let palette: OrchardPalette
    public var cardSize: CGSize = CGSize(width: 368, height: 364)
    public var dragSession: StickerDragSession?
    public var onEndDragSession: (() -> Void)?
    public var onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    public var onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    public var onPinAsCountdown: ((String, String, Int?) -> Void)?
    public var chainMembersProvider: (() -> [TaskItem])?
    public var onSelectChainMember: ((TaskItem) -> Void)?
    public var onAppendChainContinuation: ((String) -> Void)?
    public var onUnlinkChain: (() -> Void)?
    public var onReorderSubtasks: (([Int]) -> Void)?
    public var onSealProject: (() -> Void)?
    public var onApplyServePreset: ((TennisServePreset) -> Void)?
    public var onSliceLemonIcebreaker: ((Bool) -> Void)?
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
    @ViewState private var newSubtaskTitle: String = ""
    @ViewState private var brushSlashAt: Date? = nil
    @ViewState private var fruitBurstAt: Date? = nil
    @ViewState private var isPressingCard: Bool = false
    @ViewState private var pendingCompleteLock: Bool = false
    @ViewState private var checkboxNormCenter: CGPoint = CGPoint(x: 0.09, y: 0.64)

    public init(
        task: TaskItem,
        subtasks: [TaskItem],
        isSubtasksExpanded: Bool,
        isSubtasksRecentlyCleared: Bool = false,
        isHighlighted: Bool = false,
        isPendingSealPrompt: Bool = false,
        isPendingServeSetup: Bool = false,
        todayYMD: String,
        timeZone: TimeZone,
        lists: [TaskList],
        palette: OrchardPalette,
        cardSize: CGSize = CGSize(width: 368, height: 364),
        dragSession: StickerDragSession? = nil,
        onEndDragSession: (() -> Void)? = nil,
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        chainMembersProvider: (() -> [TaskItem])? = nil,
        onSelectChainMember: ((TaskItem) -> Void)? = nil,
        onAppendChainContinuation: ((String) -> Void)? = nil,
        onUnlinkChain: (() -> Void)? = nil,
        onReorderSubtasks: (([Int]) -> Void)? = nil,
        onSealProject: (() -> Void)? = nil,
        onApplyServePreset: ((TennisServePreset) -> Void)? = nil,
        onSliceLemonIcebreaker: ((Bool) -> Void)? = nil,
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
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.lists = lists
        self.palette = palette
        self.cardSize = cardSize
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
        self.chainMembersProvider = chainMembersProvider
        self.onSelectChainMember = onSelectChainMember
        self.onAppendChainContinuation = onAppendChainContinuation
        self.onUnlinkChain = onUnlinkChain
        self.onReorderSubtasks = onReorderSubtasks
        self.onSealProject = onSealProject
        self.onApplyServePreset = onApplyServePreset
        self.onSliceLemonIcebreaker = onSliceLemonIcebreaker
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
        let srcX = Double(checkboxNormCenter.x)
        let srcY = Double(checkboxNormCenter.y)

        let isDone = (task.status == .done)
        if isDone || reduceMotion {
            withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82)) {
                onToggleComplete(task, srcX, srcY)
            }
            return
        }

        // 单主线三拍完成叙事：第 1 拍（0–120ms）行内勾选钮点亮 + 毛笔飞白划字 -> 第 2 拍真实坐标飞果入签 -> 第 3 拍竹签落槽
        pendingCompleteLock = true
        let stampNow = Date()
        brushSlashAt = stampNow
        fruitBurstAt = stampNow
        withAnimation(.easeOut(duration: 0.08)) {
            isPressingCard = true
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 115_000_000)
            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                isPressingCard = false
                onToggleComplete(task, srcX, srcY)
            }
            try? await Task.sleep(nanoseconds: 480_000_000)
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
                    .scaleEffect(pendingCompleteLock ? 1.10 : 1.0)
                    .opacity(task.virtualOccurrence ? 0.48 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(task.virtualOccurrence || pendingCompleteLock)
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
                                .font(.system(size: 9.2, weight: .bold, design: .serif))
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
                    // 网球无循环规则任务内联「一键发球定拍条」
                    if !isDone && !isSyntheticLog && task.fruitKind == .tennis && task.recur == nil,
                       let applyServe = onApplyServePreset {
                        HStack(spacing: 4) {
                            Text("发球：")
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundStyle(palette.fruitCat(.tennis))
                            ForEach(TennisServePreset.allCases) { preset in
                                Button(preset.label) {
                                    HapticsEngine.tick()
                                    applyServe(preset)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 9.2, weight: .semibold))
                                .foregroundStyle(palette.fruitCat(.tennis))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(palette.fruitTone(.tennis), in: Capsule())
                                .overlay(
                                    Capsule().strokeBorder(
                                        palette.fruitCat(.tennis).opacity(isPendingServeSetup ? 0.65 : 0.32),
                                        lineWidth: 0.8
                                    )
                                )
                            }
                        }
                        .padding(.top, 1)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isSyntheticLog else { return }
                    showEditPopover = true
                }

                Spacer(minLength: 4)

                // 3. 行尾信息列常驻显示 + 四果内联专属微动作（拔签收印 / 切一刀 5m 破冰）
                HStack(spacing: 4) {
                    if !isDone && !isSyntheticLog && task.fruitKind == .tanghulu &&
                        (isPendingSealPrompt || (task.subtasks.total > 0 && task.subtasks.done == task.subtasks.total)),
                       let sealAction = onSealProject {
                        Button {
                            HapticsEngine.stamp()
                            sealAction()
                        } label: {
                            Text("拔签收印")
                                .font(.system(size: 9.5, weight: .bold, design: .serif))
                                .foregroundStyle(palette.onBrand)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.brand, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("子果已满 · 拔签盖下『收』字朱印并挂上陈列架")
                    }

                    if !isDone && !isSyntheticLog &&
                        (overdueDays >= 2 || (isHovered && (overdueDays >= 1 || task.fruitKind == .lemon))),
                       let sliceAction = onSliceLemonIcebreaker {
                        Button {
                            HapticsEngine.tick()
                            sliceAction(false)
                        } label: {
                            Text("切一刀 5m")
                                .font(.system(size: 9.2, weight: .bold))
                                .foregroundStyle(palette.fruitCat(.lemon))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(palette.fruitTone(.lemon), in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon).opacity(0.45), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .help("拆出一小步 5 分钟即可做完的破冰子任务，专治不想动")
                    }
                    if isHovered && !isDone && !isSyntheticLog && task.subtasks.total == 0 {
                        Button {
                            HapticsEngine.tick()
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                                onToggleExpandSubtasks()
                            }
                        } label: {
                            Image(systemName: "list.bullet.indent")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .frame(width: 19, height: 19)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4.5))
                        }
                        .buttonStyle(.plain)
                        .help("展开/添加子任务竹签串")
                    }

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
                            .foregroundStyle(palette.brand.opacity(0.88))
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
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .gesture(
                (!isDone && !isSyntheticLog && task.recur == nil && !task.virtualOccurrence && dragSession != nil)
                    ? DragGesture(minimumDistance: 5, coordinateSpace: .named("StickerCardSpace"))
                        .onChanged { g in
                            dragSession?.beginOrUpdateDrag(task: task, locationInCard: g.location)
                        }
                        .onEnded { _ in
                            onEndDragSession?()
                        }
                    : nil
            )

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
                                ForEach(Array(subtasks.enumerated()), id: \.element.id) { subIdx, sub in
                                    HStack(spacing: 7) {
                                        Button {
                                            HapticsEngine.tick()
                                            onToggleComplete(sub, nil, nil)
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
                                        Spacer(minLength: 4)

                                        if subtasks.count >= 2, let reorder = onReorderSubtasks {
                                            HStack(spacing: 2) {
                                                Button {
                                                    guard subIdx > 0 else { return }
                                                    var ids = subtasks.map(\.id)
                                                    ids.swapAt(subIdx, subIdx - 1)
                                                    HapticsEngine.tick()
                                                    reorder(ids)
                                                } label: {
                                                    Image(systemName: "chevron.up")
                                                        .font(.system(size: 8.5, weight: .bold))
                                                        .foregroundStyle(subIdx > 0 ? palette.inkFaint : palette.line)
                                                        .frame(width: 14, height: 14)
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(subIdx == 0)

                                                Button {
                                                    guard subIdx + 1 < subtasks.count else { return }
                                                    var ids = subtasks.map(\.id)
                                                    ids.swapAt(subIdx, subIdx + 1)
                                                    HapticsEngine.tick()
                                                    reorder(ids)
                                                } label: {
                                                    Image(systemName: "chevron.down")
                                                        .font(.system(size: 8.5, weight: .bold))
                                                        .foregroundStyle(subIdx + 1 < subtasks.count ? palette.inkFaint : palette.line)
                                                        .frame(width: 14, height: 14)
                                                }
                                                .buttonStyle(.plain)
                                                .disabled(subIdx + 1 >= subtasks.count)
                                            }
                                        }
                                    }
                                    .padding(.leading, 11.5)
                                    .padding(.trailing, 8)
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
                    .offset(y: (isSubtasksRecentlyCleared && !reduceMotion) ? -4 : 0)
                    .animation(.spring(response: 0.25, dampingFraction: 0.80), value: isSubtasksRecentlyCleared)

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
                if (task.fruitKind == .tennis || task.recur != nil) && !isDone {
                    TennisCourtNetBackdrop(palette: palette)
                        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                }
                if overdueDays > 0 && !isDone {
                    LinearGradient(
                        colors: [palette.fruitFill(.lemon).opacity(sourAlpha), .clear],
                        startPoint: .leading,
                        endPoint: .center
                    )
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                }
                if !isSyntheticLog && task.fruitKind == .tanghulu && (task.subtasks.total > 0 || task.chain != nil) {
                    VerticalBambooSpineAccessory(palette: palette)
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
        .scaleEffect(isPressingCard ? 0.985 : 1.0)
        .opacity(dragSession?.draggingTask?.id == task.id ? 0.42 : 1.0)
        .onHover { h in isHovered = h }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                palette: palette,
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
                Button("撤回此次完成打卡") { onToggleComplete(task, nil, nil) }
            } else {
                Button("编辑果签…") { showEditPopover = true }
                if !isDone && task.fruitKind == .tanghulu && task.subtasks.total > 0 && task.subtasks.done == task.subtasks.total,
                   let sealAction = onSealProject {
                    Button("拔签盖「收」印（挂入陈列架）") { sealAction() }
                }
                if !isDone && (overdueDays >= 1 || task.fruitKind == .lemon),
                   let sliceAction = onSliceLemonIcebreaker {
                    Button("切一刀 · 拆出 5 分钟破冰首步") { sliceAction(false) }
                    Button("切一刀并开启 5 分钟破冰微专注") { sliceAction(true) }
                }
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
    var chainMembers: [TaskItem] = []
    let onAiDecompose: ((String, String) async -> [DecomposeStepItem])?
    let onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)?
    let onPinAsCountdown: ((String, String, Int?) -> Void)?
    var onAppendChainContinuation: ((String) -> Void)?
    var onUnlinkChain: (() -> Void)?
    var onApplyServePreset: ((TennisServePreset) -> Void)?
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
    @ViewState private var chainAppendTitle: String = ""

    init(
        task: TaskItem,
        lists: [TaskList],
        palette: OrchardPalette,
        chainMembers: [TaskItem] = [],
        onAiDecompose: ((String, String) async -> [DecomposeStepItem])? = nil,
        onCommitDecomposedSteps: (([DecomposeStepItem]) -> Void)? = nil,
        onPinAsCountdown: ((String, String, Int?) -> Void)? = nil,
        onAppendChainContinuation: ((String) -> Void)? = nil,
        onUnlinkChain: (() -> Void)? = nil,
        onApplyServePreset: ((TennisServePreset) -> Void)? = nil,
        onSave: @escaping (String, String, Int, Int?) -> Void,
        onReschedule: @escaping (Int) -> Void,
        onErase: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.palette = palette
        self.chainMembers = chainMembers
        self.onAiDecompose = onAiDecompose
        self.onCommitDecomposedSteps = onCommitDecomposedSteps
        self.onPinAsCountdown = onPinAsCountdown
        self.onAppendChainContinuation = onAppendChainContinuation
        self.onUnlinkChain = onUnlinkChain
        self.onApplyServePreset = onApplyServePreset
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

    /// 快捷改期、拆解、设发球、延续链或设为倒数签前，若存在未保存的标题/备注/优先级/清单改动先自动落库；若标题为空则中止留在原地（严守 `AGENTS.md` `saveThen`）
    @discardableResult
    private func saveDraftIfDirty() -> Bool {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        if isDirty {
            onSave(clean, notes, priority, selectedListID)
        }
        return true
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
                        guard saveDraftIfDirty() else { return }
                        onReschedule(0)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("明天") {
                        guard saveDraftIfDirty() else { return }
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
                            guard saveDraftIfDirty() else { return }
                            let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            pinCD(clean, notes, selectedListID)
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
                            guard saveDraftIfDirty() else { return }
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

            // v2.3.0 网球未设循环时的快捷发球定拍条 + 任务延续链（严格区分「添加后续」与「接到链尾」）
            if let applyServe = onApplyServePreset,
               task.recur == nil,
               lists.first(where: { $0.id == selectedListID })?.kind == .tennis {
                HStack(spacing: 4) {
                    Text("网球发球：")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.fruitCat(.tennis))
                    ForEach(TennisServePreset.allCases) { preset in
                        Button(preset.label) {
                            guard saveDraftIfDirty() else { return }
                            applyServe(preset)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.8, weight: .semibold))
                        .foregroundStyle(palette.fruitCat(.tennis))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(palette.fruitTone(.tennis), in: Capsule())
                    }
                }
            }

            if let appendChain = onAppendChainContinuation, task.parent_id == nil {
                let tailTask = chainMembers.last ?? task
                let isAtTail = (task.chain == nil || tailTask.realTaskID == task.realTaskID)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(task.chain != nil ? "延续链 · 第 \(task.chain!.pos)/\(task.chain!.total) 环" : "串联后续任务（延续链）")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                        Spacer()
                        if task.chain != nil, let unlink = onUnlinkChain {
                            Button("断开链") {
                                guard saveDraftIfDirty() else { return }
                                unlink()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                        }
                    }
                    HStack(spacing: 5) {
                        TextField(
                            isAtTail ? "下一环任务标题…" : "接在链尾「\(tailTask.title)」后…",
                            text: $chainAppendTitle
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10.5))
                        Button(isAtTail ? "添加后续" : "接到链尾") {
                            let cleanNext = chainAppendTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleanNext.isEmpty else { return }
                            guard saveDraftIfDirty() else { return }
                            chainAppendTitle = ""
                            appendChain(cleanNext)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("新任务永远接在整串最后一颗「\(tailTask.title)」后面")
                    }
                }
                .padding(6.5)
                .background(palette.trayBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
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
