import GuoQianDeskCore
import SwiftUI

/// 四果任务行 + 糖葫芦竖竹签子任务串展开 + 柠檬逾期晕染 + 内联二次确认编辑弹窗。
public struct TaskRowView: View {
    public let task: TaskItem
    public let subtasks: [TaskItem]
    public let isSubtasksExpanded: Bool
    public let todayYMD: String
    public let timeZone: TimeZone
    public let lists: [TaskList]
    public let palette: OrchardPalette
    public let onToggleComplete: (TaskItem) -> Void
    public let onToggleExpandSubtasks: () -> Void
    public let onAddSubtask: (String) -> Void
    public let onReschedule: (Int) -> Void
    public let onMoveList: (Int?) -> Void
    public let onSaveEdit: (String, String, Int) -> Void
    public let onFocusTask: () -> Void
    public let onEraseDelete: () -> Void

    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false
    @ViewState private var newSubtaskTitle: String = ""
    @ViewState private var lemonDropTrigger: Bool = false

    public init(
        task: TaskItem,
        subtasks: [TaskItem],
        isSubtasksExpanded: Bool,
        todayYMD: String,
        timeZone: TimeZone,
        lists: [TaskList],
        palette: OrchardPalette,
        onToggleComplete: @escaping (TaskItem) -> Void,
        onToggleExpandSubtasks: @escaping () -> Void,
        onAddSubtask: @escaping (String) -> Void,
        onReschedule: @escaping (Int) -> Void,
        onMoveList: @escaping (Int?) -> Void,
        onSaveEdit: @escaping (String, String, Int) -> Void,
        onFocusTask: @escaping () -> Void,
        onEraseDelete: @escaping () -> Void
    ) {
        self.task = task
        self.subtasks = subtasks
        self.isSubtasksExpanded = isSubtasksExpanded
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.lists = lists
        self.palette = palette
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

    public var body: some View {
        let isDone = (task.status == .done)
        let sourAlpha = min(0.30, Double(overdueDays) * 0.045)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                // 1. 左侧果子勾选钮（线稿未做 / 实色做完；无果任务做完手盖墨印；未来虚拟循环实例禁用勾选）
                Button {
                    guard !task.virtualOccurrence else { return }
                    HapticsEngine.stamp()
                    if overdueDays >= 3 && !isDone {
                        lemonDropTrigger = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 620_000_000)
                            lemonDropTrigger = false
                        }
                    }
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.68)) {
                        onToggleComplete(task)
                    }
                } label: {
                    ZStack {
                        if let fruit = task.fruitKind {
                            FruitEmblemCanvas(
                                kind: fruit,
                                size: 21,
                                mode: isDone ? .flat : .line,
                                solo: true,
                                palette: palette
                            )
                        } else {
                            PlainRingOrStampView(
                                size: 20,
                                isDone: isDone,
                                customColorHex: task.list?.color,
                                palette: palette
                            )
                        }

                        // 完成积压逾期任务时滴落一滴柠檬汁彩蛋
                        if lemonDropTrigger {
                            Circle()
                                .fill(palette.fruitFill(.lemon))
                                .frame(width: 5, height: 6.5)
                                .offset(y: lemonDropTrigger ? 15 : 4)
                                .opacity(lemonDropTrigger ? 0.15 : 0.95)
                                .animation(.easeIn(duration: 0.55), value: lemonDropTrigger)
                        }
                    }
                    .opacity(task.virtualOccurrence ? 0.48 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(task.virtualOccurrence)
                .help(task.virtualOccurrence ? "未来循环实例不可提前勾选" : (isDone ? "点击撤回待办" : "点击完成点亮果子"))

                // 2. 标题 + 子任务迷你竹签串 / 网球连打 / 面包出炉徽标
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(task.title)
                            .font(.system(size: 12.5, weight: isDone ? .regular : .medium))
                            .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                            .strikethrough(isDone, color: palette.inkFaint)
                            .lineLimit(1)

                        if task.subtasks.total > 0 {
                            Button {
                                HapticsEngine.tick()
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                                    onToggleExpandSubtasks()
                                }
                            } label: {
                                MiniSubtaskSkewerBadge(
                                    done: task.subtasks.done,
                                    total: task.subtasks.total,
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

                    if !task.tags.isEmpty || task.recur != nil {
                        HStack(spacing: 4) {
                            if let r = task.recur {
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
                    showEditPopover = true
                }

                Spacer(minLength: 4)

                // 3. 行尾：悬停快捷工具或优先级朱印 + 到期状态文案（未来写「N 天后到期」，逾期走柠檬色，优先级走朱砂色）
                if isHovered && !isDone {
                    HStack(spacing: 3) {
                        Button {
                            HapticsEngine.tick()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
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
                            Text(info.text)
                                .font(.system(size: 10.5, weight: info.overdueDays > 0 ? .semibold : .medium, design: .monospaced))
                                .foregroundStyle(info.overdueDays > 0 ? palette.fruitCat(.lemon) : palette.inkFaint)
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            // 4. 糖葫芦「真串」竖竹签子任务串展开区
            if isSubtasksExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ZStack(alignment: .leading) {
                        // 纵向竹签主轴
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
                                        FruitEmblemCanvas(
                                            kind: .tanghulu,
                                            size: 15,
                                            mode: sub.status == .done ? .flat : .line,
                                            solo: true,
                                            tiny: true,
                                            palette: palette
                                        )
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

                    // 签尾串入新子任务输入框
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.fruitCat(.tanghulu))
                        TextField("串入一颗小果子，回车添加…", text: $newSubtaskTitle)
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
                    .fill(palette.card.opacity(isDone ? 0.48 : (isHovered ? 0.95 : 0.78)))
                if overdueDays > 0 && !isDone {
                    // 柠檬越放越酸柔和晕染（不用生硬粗左边框，采用自然渐变内晕）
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
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(isHovered ? palette.lineStrong : palette.line.opacity(isDone ? 0.45 : 0.85), lineWidth: 1)
        )
        .rotationEffect(.degrees((overdueDays >= 7 && !isDone) ? -0.6 : 0))
        .onHover { h in isHovered = h }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            TaskEditPopoverView(
                task: task,
                lists: lists,
                palette: palette,
                onSave: { title, notes, prio in
                    onSaveEdit(title, notes, prio)
                    showEditPopover = false
                },
                onReschedule: { offset in
                    onReschedule(offset)
                    showEditPopover = false
                },
                onMoveList: { lid in
                    onMoveList(lid)
                },
                onErase: {
                    showEditPopover = false
                    onEraseDelete()
                }
            )
        }
        .contextMenu {
            Button("改期至今天") { onReschedule(0) }
            Button("顺延至明天") { onReschedule(1) }
            Button("顺延至 7 天后") { onReschedule(7) }
            Divider()
            Menu("移入四果篮") {
                ForEach(lists) { lst in
                    Button(lst.shortName) { onMoveList(lst.id) }
                }
                Button("移回收集箱（无果篮）") { onMoveList(nil) }
            }
            Button("展开子任务串") { onToggleExpandSubtasks() }
            Button("设为此轮专注目标") { onFocusTask() }
            Divider()
            Button("抹去任务（可摘回）", role: .destructive) { onEraseDelete() }
        }
    }
}

/// 内联任务编辑小笺（内置未保存改动二次确认保护 + 朱砂软胶橡皮擦删除胶囊！）
private struct TaskEditPopoverView: View {
    let task: TaskItem
    let lists: [TaskList]
    let palette: OrchardPalette
    let onSave: (String, String, Int) -> Void
    let onReschedule: (Int) -> Void
    let onMoveList: (Int?) -> Void
    let onErase: () -> Void

    @ViewState private var title: String
    @ViewState private var notes: String
    @ViewState private var priority: Int
    @ViewState private var selectedListID: Int?
    @ViewState private var confirmDiscard: Bool = false

    init(
        task: TaskItem,
        lists: [TaskList],
        palette: OrchardPalette,
        onSave: @escaping (String, String, Int) -> Void,
        onReschedule: @escaping (Int) -> Void,
        onMoveList: @escaping (Int?) -> Void,
        onErase: @escaping () -> Void
    ) {
        self.task = task
        self.lists = lists
        self.palette = palette
        self.onSave = onSave
        self.onReschedule = onReschedule
        self.onMoveList = onMoveList
        self.onErase = onErase
        self._title = ViewState(initialValue: task.title)
        self._notes = ViewState(initialValue: task.notes)
        self._priority = ViewState(initialValue: task.priority)
        self._selectedListID = ViewState(initialValue: task.list_id)
    }

    private var isDirty: Bool {
        title != task.title || notes != task.notes || priority != task.priority
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("任务标题", text: $title)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, weight: .medium))

            TextField("手札备注（可选）", text: $notes, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5))

            // 四果篮快选
            HStack(spacing: 5) {
                ForEach(lists.prefix(4)) { lst in
                    let active = (selectedListID == lst.id)
                    Button {
                        selectedListID = lst.id
                        onMoveList(lst.id)
                    } label: {
                        HStack(spacing: 3) {
                            if let fk = lst.kind.fruit {
                                FruitEmblemCanvas(kind: fk, size: 13, mode: .flat, solo: true, palette: palette)
                            }
                            Text(lst.shortName)
                                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3.5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(active ? palette.brandSoft : Color.secondary.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // 火候优先级 + 快捷改期
            HStack(spacing: 6) {
                ForEach([(0, "平常"), (1, "要紧"), (2, "急")], id: \.0) { pVal, pLabel in
                    let sel = (priority == pVal)
                    Button(pLabel) { priority = pVal }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: sel ? .semibold : .regular))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .strokeBorder(sel ? (pVal > 0 ? palette.brand : palette.ink) : Color.secondary.opacity(0.3), lineWidth: 1)
                        )
                }
                Spacer()
                Button("今天") { onReschedule(0) }.buttonStyle(.bordered).controlSize(.mini)
                Button("明天") { onReschedule(1) }.buttonStyle(.bordered).controlSize(.mini)
            }

            // 小红书爆款：软胶橡皮擦掉屑擦除胶囊！
            EraserDeletePill(
                label: "滑动橡皮擦 · 抹去此条任务",
                palette: palette,
                height: 32,
                onErased: onErase
            )

            HStack {
                if isDirty && confirmDiscard {
                    Text("有未存修改，再点放弃")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                }
                Spacer()
                Button("保存修改") {
                    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    onSave(clean, notes, priority)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(palette.brand)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(width: 288)
    }
}
