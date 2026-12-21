import AppKit
import GuoQianDeskCore
import SwiftUI

/// v2.3.0 「四果百戏 · 专属微工坊」四大差异化交互舞台（100% 纯矢量零 Emoji、严守 `AGENTS.md` 四果铺规矩）：
/// 1. `TanghuluSkewerAtelierView`（糖葫芦 · 串签坊）：短横杆首尾相连「收签陈列架」+ 贯通竖竹签延续链串组 + 子果上下排序真串 + 拔签盖「收」印；
/// 2. `TennisRallyCourtAtelierView`（网球 · 对打球场）：单行句读球场记分牌 + 待定拍一键发球舱 + 近 14 日回球落点轨迹带与顺手挥拍回球钮；
/// 3. `BreadBakeryTrayAtelierView`（面包 · 三炉烘焙坊）：7 片扇形金黄出炉炉头 + 日常口粮配方一键铺盘 + 早炉/午炉/晚炉双列口粮方砖（单击烤熟飘麦香热气）；
/// 4. `LemonPressIcebreakerAtelierView`（柠檬 · 鲜榨破冰台）：全局积酸度数计 + 「切一刀 · 5m 破冰」自动拆首步与 5 分钟破冰微专注 + 榨汁回甘。
public struct FourFruitAtelierContainerView: View {
    public let fruit: FruitKind
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let cardSize: CGSize
    public let dragSession: StickerDragSession
    public let onSelectTask: (TaskItem) -> Void

    public init(
        fruit: FruitKind,
        store: WorkspaceCoordinator,
        palette: OrchardPalette,
        cardSize: CGSize,
        dragSession: StickerDragSession,
        onSelectTask: @escaping (TaskItem) -> Void
    ) {
        self.fruit = fruit
        self.store = store
        self.palette = palette
        self.cardSize = cardSize
        self.dragSession = dragSession
        self.onSelectTask = onSelectTask
    }

    public static func atelierBadgeTitle(for fruit: FruitKind) -> String {
        switch fruit {
        case .tanghulu: return "串签坊"
        case .tennis: return "对打场"
        case .bread: return "烘焙坊"
        case .lemon: return "破冰台"
        }
    }

    private var atelierHeaderTitle: String {
        switch fruit {
        case .tanghulu: return "糖葫芦 · 串签坊"
        case .tennis: return "网球 · 对打球场"
        case .bread: return "面包 · 三炉烘焙坊"
        case .lemon: return "柠檬 · 鲜榨破冰台"
        }
    }

    private var atelierMotto: String {
        switch fruit {
        case .tanghulu: return "竹签穿果 · 步步成串 · 满签收印"
        case .tennis: return "隔网挥拍 · 十四日落点 · 循环不息"
        case .bread: return "朝昼夕三炉 · 单击出炉 · 七片成条"
        case .lemon: return "切一刀五分钟破冰 · 榨酸回甘"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 工坊题铭横匾（标签位果子一律实色 flat）
            HStack(spacing: 6) {
                FruitEmblemCanvas(kind: fruit, size: 15, mode: .flat, solo: true, palette: palette)
                Text(atelierHeaderTitle)
                    .font(.system(size: 11.5, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)
                Text("·")
                    .foregroundStyle(palette.inkFaint)
                Text(atelierMotto)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.inkSoft)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(palette.fruitTone(fruit).opacity(palette.isDark ? 0.42 : 0.62), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s)
                    .strokeBorder(palette.fruitCat(fruit).opacity(0.32), lineWidth: 1)
            )

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 8) {
                    switch fruit {
                    case .tanghulu:
                        TanghuluSkewerAtelierView(store: store, palette: palette, onSelectTask: onSelectTask)
                    case .tennis:
                        TennisRallyCourtAtelierView(store: store, palette: palette, onSelectTask: onSelectTask)
                    case .bread:
                        BreadBakeryTrayAtelierView(store: store, palette: palette, onSelectTask: onSelectTask)
                    case .lemon:
                        LemonPressIcebreakerAtelierView(store: store, palette: palette, onSelectTask: onSelectTask)
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }
}

// MARK: - 1. 糖葫芦 · 串签坊（短横杆收签陈列架 + 延续链串组 + 子果真串 + 拔签盖「收」印）

private struct TanghuluSkewerAtelierView: View {
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onSelectTask: (TaskItem) -> Void

    @ViewState private var expandAllTrophies: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. 顶部「收签陈列架」（严守 `AGENTS.md`：每格自带一段竹横杆、首尾相连，只有一根签时是一根短横杆挂一根签，超 4 根默认露一行）
            trophyRackCard

            // 2. 延续链竹签组（`prev_id` 串联，左侧贯通竹签，链尾一键续串）
            ForEach(Array(store.tanghuluChainGroups.enumerated()), id: \.offset) { _, group in
                ChainSkewerGroupCard(
                    members: group,
                    store: store,
                    palette: palette,
                    onToggleComplete: { store.toggleComplete($0) },
                    onAppendTail: { tailTitle in
                        if let last = group.last {
                            _ = store.appendContinuationTask(after: last, title: tailTitle)
                        }
                    },
                    onSelectMember: onSelectTask
                )
            }

            // 3. 项目子果真串卡（默认展开竖竹签子果串，支持上下调序、签尖新串子果与满串拔签收印）
            if store.tanghuluChainGroups.isEmpty && store.tanghuluProjectTasks.isEmpty {
                VStack(spacing: 5) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 22, mode: .flat, solo: true, palette: palette)
                    Text("串签坊尚无待办项目 · 在下方速记或把大任务拖入〔糖葫芦〕果袋成串")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ForEach(store.tanghuluProjectTasks) { project in
                    TrueSkewerProjectCard(
                        project: project,
                        subtasks: store.subtasksByParent[project.id] ?? [],
                        isPendingSeal: store.pendingSealPromptTaskID == project.realTaskID,
                        store: store,
                        palette: palette,
                        onSelectTask: onSelectTask,
                        onToggleComplete: { store.toggleComplete($0) },
                        onAddSubBerry: { berryTitle in
                            _ = store.createTask(draft: TaskDraft(
                                title: berryTitle,
                                list_id: project.list_id,
                                parent_id: project.realTaskID
                            ))
                            store.expandedSubtaskParentIDs.insert(project.realTaskID)
                            store.reloadAllFromActiveRepo()
                        },
                        onReorderSubBerries: { nextIDs in
                            store.reorderSubtasks(parentID: project.realTaskID, orderedSubtaskIDs: nextIDs)
                        },
                        onAppendContinuation: { contTitle in
                            _ = store.appendContinuationTask(after: project, title: contTitle)
                        },
                        onSealSkewer: {
                            store.sealTanghuluProject(project)
                        }
                    )
                }
            }
        }
    }

    private var trophyRackCard: some View {
        let all = store.sealedSkewers
        let perRow = 4
        let shown = expandAllTrophies ? all : Array(all.prefix(perRow))
        let rows: [[SealedSkewerRecord]] = stride(from: 0, to: shown.count, by: perRow).map {
            Array(shown[$0..<min($0 + perRow, shown.count)])
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("收签陈列架")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                Text("· 已收 \(all.count) 签")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
                Spacer()
                if all.count > perRow {
                    Button(expandAllTrophies ? "收起" : "展开全部 \(all.count) 件") {
                        HapticsEngine.tick()
                        expandAllTrophies.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(palette.brand)
                }
            }

            if all.isEmpty {
                // 真实数据为 0 时：一根短横杆留虚位引导，不铺占满首屏的大空框
                HStack(spacing: 8) {
                    ZStack(alignment: .top) {
                        Capsule()
                            .fill(palette.stickCore)
                            .frame(width: 68, height: 3)
                        Capsule()
                            .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .frame(width: 3.5, height: 36)
                            .padding(.top, 3)
                    }
                    Text("将项目拆出子果并全部点亮，盖下『收』印即挂上此架")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Spacer(minLength: 2)
                }
                .padding(.vertical, 4)
            } else {
                // 每格自带一段竹横杆、首尾无缝相连；只有 1 根签时就是「一根短横杆挂一根签」！
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                        HStack(alignment: .top, spacing: 0) {
                            ForEach(Array(rowItems.enumerated()), id: \.element.id) { colIdx, rec in
                                HangingTrophySkewerCell(
                                    record: rec,
                                    rowCount: rowItems.count,
                                    isFirstInRow: colIdx == 0,
                                    isLastInRow: colIdx == rowItems.count - 1,
                                    palette: palette
                                )
                            }
                            if rowItems.count < perRow {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.card.opacity(0.82), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
    }
}

private struct HangingTrophySkewerCell: View {
    let record: SealedSkewerRecord
    let rowCount: Int
    let isFirstInRow: Bool
    let isLastInRow: Bool
    let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false

    var body: some View {
        let shownBerries = min(4, max(1, record.berryCount))
        let shortMD = record.sealedYMD.count >= 10 ? String(record.sealedYMD.suffix(5)) : record.sealedYMD
        let isWideRow = rowCount <= 2
        let cellW: CGFloat = rowCount == 1 ? 196 : (rowCount == 2 ? 156 : 86)

        VStack(spacing: 3) {
            // 每格自带一段竹横杆，首尾相连
            ZStack {
                GeometryReader { geo in
                    let w = geo.size.width
                    Canvas { (ctx: inout GraphicsContext, _: CGSize) in
                        let x0: CGFloat = isFirstInRow ? 4 : 0
                        let x1: CGFloat = isLastInRow ? (w - 4) : w
                        var bar = Path()
                        bar.move(to: CGPoint(x: x0, y: 2.5))
                        bar.addLine(to: CGPoint(x: x1, y: 2.5))
                        ctx.stroke(bar, with: .color(palette.stickCore), style: StrokeStyle(lineWidth: 3.0, lineCap: isFirstInRow || isLastInRow ? .round : .butt))

                        var hi = Path()
                        hi.move(to: CGPoint(x: x0, y: 1.6))
                        hi.addLine(to: CGPoint(x: x1, y: 1.6))
                        ctx.stroke(hi, with: .color(palette.stickLight), lineWidth: 0.9)
                    }
                }
                .frame(height: 5)

                // 朱砂丝绳挂结
                RoundedRectangle(cornerRadius: 1.2)
                    .fill(palette.brand)
                    .frame(width: 5, height: 5)
            }

            // 垂挂的微缩山楂竹签
            ZStack {
                Capsule()
                    .fill(palette.stickCore)
                    .frame(width: 2.0, height: 42)
                VStack(spacing: 1.5) {
                    ForEach(0..<shownBerries, id: \.self) { _ in
                        Circle()
                            .fill(palette.fruitFill(.tanghulu))
                            .overlay(
                                Circle().strokeBorder(
                                    palette.isDark ? palette.fruitDeep(.tanghulu) : palette.fruitLine,
                                    lineWidth: 0.9
                                )
                            )
                            .frame(width: 8.2, height: 8.2)
                    }
                }
            }
            .rotationEffect(.degrees((isHovered && !reduceMotion) ? -4.5 : 0), anchor: .top)
            .animation(.spring(response: 0.28, dampingFraction: 0.58), value: isHovered)

            if isWideRow {
                // 严守 `AGENTS.md`：陈列架仅 1–2 根签时放宽横杆并将「名称 · 日期」排在同一行，不把标题挤成 74pt 截断
                HStack(spacing: 3.5) {
                    Text(record.title)
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("· \(shortMD)")
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .frame(width: cellW - 8)
            } else {
                Text(record.title)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                    .frame(width: 80)

                Text("\(shortMD) · \(record.berryCount)颗")
                    .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
            }
        }
        .frame(width: cellW)
        .onHover { isHovered = $0 }
        .help("\(record.title)（\(record.sealedYMD) 收签，共 \(record.berryCount) 颗）")
    }
}

private struct ChainSkewerGroupCard: View {
    let members: [TaskItem]
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onToggleComplete: (TaskItem) -> Void
    let onAppendTail: (String) -> Void
    let onSelectMember: (TaskItem) -> Void

    @ViewState private var tailInput: String = ""

    var body: some View {
        let doneCount = members.filter { $0.status == .done }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("延续链长串")
                    .font(.system(size: 10.2, weight: .bold))
                    .foregroundStyle(palette.fruitCat(.tanghulu))
                Text("· 亮了 \(doneCount) / \(members.count) 环")
                    .font(.system(size: 9.8, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
                Spacer()
            }

            // 左侧贯通竖竹签（不另画多余节点圆，每行勾选钮即该颗山楂，严守 `AGENTS.md`）
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.stickCore)
                    .frame(width: 2.4)
                    .padding(.leading, 9.2)
                    .padding(.vertical, 6)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(members.enumerated()), id: \.element.id) { idx, item in
                        let isDone = (item.status == .done)
                        HStack(spacing: 8) {
                            Button {
                                HapticsEngine.stamp()
                                onToggleComplete(item)
                            } label: {
                                FruitEmblemCanvas(
                                    kind: item.fruitKind ?? .tanghulu,
                                    size: 19,
                                    mode: isDone ? .flat : .line,
                                    solo: true,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)

                            AtelierInlineEditTitleButton(
                                task: item,
                                store: store,
                                palette: palette,
                                onLocateInList: onSelectMember
                            ) {
                                HStack(spacing: 4) {
                                    Text("\(idx + 1).")
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.inkFaint)
                                    Text(item.title)
                                        .font(.system(size: 11.8, weight: isDone ? .regular : .medium))
                                        .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                                        .strikethrough(isDone, color: palette.inkFaint)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 4)
                        }
                    }
                }
            }

            HStack(spacing: 5) {
                Image(systemName: "link.badge.plus")
                    .font(.system(size: 10))
                    .foregroundStyle(palette.fruitCat(.tanghulu))
                TextField("接到链尾「\(members.last?.title ?? "")」之后，回车续串…", text: $tailInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.8))
                    .foregroundStyle(palette.ink)
                    .onSubmit {
                        let t = tailInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        HapticsEngine.tick()
                        onAppendTail(t)
                        tailInput = ""
                    }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.card.opacity(0.86), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
    }
}

private struct TrueSkewerProjectCard: View {
    let project: TaskItem
    let subtasks: [TaskItem]
    let isPendingSeal: Bool
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onSelectTask: (TaskItem) -> Void
    let onToggleComplete: (TaskItem) -> Void
    let onAddSubBerry: (String) -> Void
    let onReorderSubBerries: ([Int]) -> Void
    let onAppendContinuation: (String) -> Void
    let onSealSkewer: () -> Void

    @ViewState private var newBerryText: String = ""
    @ViewState private var showChainInput: Bool = false
    @ViewState private var nextChainText: String = ""

    var body: some View {
        let isDone = (project.status == .done)
        let allSubsCleared = !subtasks.isEmpty && subtasks.allSatisfy { $0.status == .done }
        let readyToSeal = !isDone && (isPendingSeal || allSubsCleared)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    HapticsEngine.stamp()
                    onToggleComplete(project)
                } label: {
                    FruitEmblemCanvas(
                        kind: .tanghulu,
                        size: 21,
                        mode: isDone ? .flat : .line,
                        solo: true,
                        palette: palette
                    )
                }
                .buttonStyle(.plain)

                AtelierInlineEditTitleButton(
                    task: project,
                    store: store,
                    palette: palette,
                    onLocateInList: onSelectTask
                ) {
                    Text(project.title)
                        .font(.system(size: 12.2, weight: isDone ? .regular : .semibold))
                        .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                        .strikethrough(isDone, color: palette.inkFaint)
                        .lineLimit(1)
                }

                if !subtasks.isEmpty {
                    MiniSubtaskSkewerBadge(
                        done: subtasks.filter { $0.status == .done }.count,
                        total: subtasks.count,
                        fruit: .tanghulu,
                        palette: palette
                    )
                }

                Spacer(minLength: 4)

                if readyToSeal {
                    Button {
                        HapticsEngine.stamp()
                        onSealSkewer()
                    } label: {
                        Text("拔签盖「收」印")
                            .font(.system(size: 10, weight: .bold, design: .serif))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.brand, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else if !isDone {
                    Button {
                        HapticsEngine.tick()
                        showChainInput.toggle()
                    } label: {
                        Text("接后续链")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.trayBg, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // 默认展开的竖竹签子果串
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.stickCore)
                    .frame(width: 2.2)
                    .padding(.leading, 18)
                    .padding(.vertical, 3)

                VStack(alignment: .leading, spacing: 3.5) {
                    ForEach(Array(subtasks.enumerated()), id: \.element.id) { idx, sub in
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
                                .font(.system(size: 11.2))
                                .foregroundStyle(sub.status == .done ? palette.inkFaint : palette.inkSoft)
                                .strikethrough(sub.status == .done, color: palette.inkFaint)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if subtasks.count >= 2 && !isDone {
                                HStack(spacing: 2) {
                                    Button {
                                        guard idx > 0 else { return }
                                        var ids = subtasks.map(\.id)
                                        ids.swapAt(idx, idx - 1)
                                        HapticsEngine.tick()
                                        onReorderSubBerries(ids)
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(idx > 0 ? palette.inkFaint : palette.line)
                                            .frame(width: 14, height: 14)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx == 0)

                                    Button {
                                        guard idx + 1 < subtasks.count else { return }
                                        var ids = subtasks.map(\.id)
                                        ids.swapAt(idx, idx + 1)
                                        HapticsEngine.tick()
                                        onReorderSubBerries(ids)
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(idx + 1 < subtasks.count ? palette.inkFaint : palette.line)
                                            .frame(width: 14, height: 14)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(idx + 1 >= subtasks.count)
                                }
                            }
                        }
                        .padding(.leading, 11.5)
                    }

                    if !isDone {
                        HStack(spacing: 5) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.fruitCat(.tanghulu))
                            TextField("从签尖串入一颗山楂子果，回车添加…", text: $newBerryText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 10.8))
                                .foregroundStyle(palette.ink)
                                .onSubmit {
                                    let t = newBerryText.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !t.isEmpty else { return }
                                    HapticsEngine.tick()
                                    onAddSubBerry(t)
                                    newBerryText = ""
                                }
                        }
                        .padding(.leading, 11.5)
                    }
                }
            }
            .offset(y: readyToSeal ? -2.5 : 0)

            if showChainInput && !isDone {
                HStack(spacing: 5) {
                    TextField("下一环延续任务标题…", text: $nextChainText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10.5))
                    Button("生成延续链") {
                        let t = nextChainText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        HapticsEngine.tick()
                        onAppendContinuation(t)
                        nextChainText = ""
                        showChainInput = false
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.brand)
                    .controlSize(.mini)
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.card.opacity(isDone ? 0.52 : 0.88), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m)
                .strokeBorder(readyToSeal ? palette.brand.opacity(0.65) : palette.line, lineWidth: readyToSeal ? 1.25 : 1)
        )
    }
}

// MARK: - 2. 网球 · 对打球场（单行球场记分牌 + 待定拍一键发球舱 + 14 日回球落点轨迹带）

private struct TennisRallyCourtAtelierView: View {
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onSelectTask: (TaskItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 1. 单行句读球场记分牌（严守 `AGENTS.md`：不切成后台仪表盘四方格）
            HStack(spacing: 5) {
                Text("今日待接 \(store.tennisTodayPendingCount) 球")
                    .font(.system(size: 10.8, weight: .bold))
                    .foregroundStyle(store.tennisTodayPendingCount > 0 ? palette.fruitCat(.tennis) : palette.inkSoft)
                Text("·").foregroundStyle(palette.inkFaint)
                Text("已回 \(store.tennisTodayReturnedCount) 球")
                    .font(.system(size: 10.8, weight: .semibold))
                    .foregroundStyle(palette.ink)
                Text("·").foregroundStyle(palette.inkFaint)
                Text("最高连打 \(store.tennisBestRally) 回合")
                    .font(.system(size: 10.8, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: OrchardRadius.s)
                        .fill(palette.card.opacity(0.84))
                    TennisCourtNetBackdrop(palette: palette)
                }
            )
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.s).strokeBorder(palette.line, lineWidth: 1))

            // 2. 待定拍一键发球舱（未设循环规则的网球任务一键定拍入场）
            if !store.unruledTennisTasks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("发球定拍舱 · 选择节奏即刻开球")
                        .font(.system(size: 10.2, weight: .bold))
                        .foregroundStyle(palette.fruitCat(.tennis))

                    ForEach(store.unruledTennisTasks) { unruled in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(unruled.title)
                                .font(.system(size: 11.8, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                ForEach(TennisServePreset.allCases) { preset in
                                    Button {
                                        HapticsEngine.stamp()
                                        store.applyTennisServePreset(unruled, preset: preset)
                                    } label: {
                                        Text(preset.label)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(palette.fruitCat(.tennis))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(palette.fruitTone(.tennis), in: Capsule())
                                            .overlay(Capsule().strokeBorder(palette.fruitCat(.tennis).opacity(0.45), lineWidth: 0.9))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                            }
                        }
                        .padding(8)
                        .background(palette.card.opacity(0.92), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.s)
                                .strokeBorder(
                                    store.pendingServeRuleTaskID == unruled.realTaskID ? palette.fruitCat(.tennis) : palette.line,
                                    lineWidth: store.pendingServeRuleTaskID == unruled.realTaskID ? 1.3 : 1
                                )
                        )
                    }
                }
                .padding(9)
                .background(palette.fruitTone(.tennis).opacity(palette.isDark ? 0.22 : 0.36), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.fruitCat(.tennis).opacity(0.32), lineWidth: 1))
            }

            // 3. 近 14 日回球落点轨迹带卡
            if store.tennisCourtSnapshots.isEmpty && store.unruledTennisTasks.isEmpty {
                VStack(spacing: 5) {
                    FruitEmblemCanvas(kind: .tennis, size: 22, mode: .flat, solo: true, palette: palette)
                    Text("球场尚无对打回合 · 输入『每天晨跑』或将任务拖入〔网球〕果袋定拍发球")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ForEach(store.tennisCourtSnapshots) { snap in
                    VolleyTrajectoryCard(
                        snapshot: snap,
                        store: store,
                        palette: palette,
                        onVolleyReturn: {
                            store.toggleComplete(snap.task)
                        },
                        onSelectTask: {
                            onSelectTask(snap.task)
                        }
                    )
                }
            }
        }
    }
}

private struct VolleyTrajectoryCard: View {
    let snapshot: TennisCourtItemSnapshot
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onVolleyReturn: () -> Void
    let onSelectTask: () -> Void

    var body: some View {
        let task = snapshot.task
        let canHitToday = !snapshot.isReturnedToday && task.status == .pending && !task.virtualOccurrence

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                FruitEmblemCanvas(
                    kind: .tennis,
                    size: 18,
                    mode: snapshot.isReturnedToday ? .flat : .line,
                    solo: true,
                    palette: palette
                )
                AtelierInlineEditTitleButton(
                    task: task,
                    store: store,
                    palette: palette,
                    onLocateInList: { _ in onSelectTask() }
                ) {
                    Text(task.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                }

                if let rule = task.recur {
                    Text(rule.summaryLabel)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.fruitCat(.tennis))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(palette.fruitTone(.tennis), in: Capsule())
                }

                Spacer(minLength: 4)
                if snapshot.currentRally > 0 {
                    TennisRallyBadge(streak: snapshot.currentRally, palette: palette)
                }
            }

            // 近 14 日球场落点轨迹带（左旧 -> 右今，中间画球网虚线）
            VStack(spacing: 3) {
                ZStack {
                    Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                        let midY = size.height * 0.5
                        var baseline = Path()
                        baseline.move(to: CGPoint(x: 6, y: midY))
                        baseline.addLine(to: CGPoint(x: size.width - 6, y: midY))
                        ctx.stroke(baseline, with: .color(palette.line.opacity(0.65)), lineWidth: 1)

                        var net = Path()
                        net.move(to: CGPoint(x: size.width * 0.5, y: 2))
                        net.addLine(to: CGPoint(x: size.width * 0.5, y: size.height - 2))
                        ctx.stroke(net, with: .color(palette.fruitCat(.tennis).opacity(0.32)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    }
                    .frame(height: 18)

                    HStack(spacing: 0) {
                        ForEach(0..<snapshot.cells14Days.count, id: \.self) { idx in
                            let state = snapshot.cells14Days[idx]
                            let ymd = idx < snapshot.dayYMDs14.count ? snapshot.dayYMDs14[idx] : ""
                            ZStack {
                                switch state {
                                case .returned:
                                    FruitEmblemCanvas(kind: .tennis, size: 11.5, mode: .flat, solo: true, tiny: true, palette: palette)
                                case .pendingToday:
                                    ZStack {
                                        Circle()
                                            .strokeBorder(palette.fruitCat(.tennis).opacity(0.45), lineWidth: 1)
                                            .frame(width: 15.5, height: 15.5)
                                        FruitEmblemCanvas(kind: .tennis, size: 12, mode: .line, solo: true, tiny: true, palette: palette)
                                    }
                                case .missed:
                                    Circle()
                                        .strokeBorder(palette.inkFaint.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [1.8, 1.8]))
                                        .frame(width: 8, height: 8)
                                case .rest:
                                    Circle()
                                        .fill(palette.lineStrong.opacity(0.55))
                                        .frame(width: 3.4, height: 3.4)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .help("\(ymd) · \(volleyStateLabel(state))")
                        }
                    }
                }

                HStack {
                    Text("14 日前")
                        .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                    Spacer()
                    Text("球网")
                        .font(.system(size: 8.8, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Spacer()
                    Text("今日")
                        .font(.system(size: 8.8, weight: .semibold))
                        .foregroundStyle(palette.fruitCat(.tennis))
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(palette.trayBg.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))

            HStack {
                Text(snapshot.nextServeLabel)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkSoft)
                Spacer()
                if snapshot.isReturnedToday {
                    Text("今日已回球 ✓")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.fruitCat(.tennis))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.fruitTone(.tennis), in: Capsule())
                } else if canHitToday {
                    Button {
                        HapticsEngine.stamp()
                        onVolleyReturn()
                    } label: {
                        Text("挥拍回球")
                            .font(.system(size: 10.2, weight: .bold))
                            .foregroundStyle(palette.isDark ? Color(hex: "#161B08") : palette.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(palette.fruitFill(.tennis), in: Capsule())
                            .overlay(Capsule().strokeBorder(palette.fruitCat(.tennis), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: OrchardRadius.m)
                    .fill(palette.card.opacity(0.88))
                TennisCourtNetBackdrop(palette: palette)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
    }

    private func volleyStateLabel(_ s: VolleyCellState) -> String {
        switch s {
        case .returned: return "已挥拍回球"
        case .pendingToday: return "今日待接发球"
        case .missed: return "漏接"
        case .rest: return "休息日"
        }
    }
}

// MARK: - 3. 面包 · 三炉烘焙坊（7 片扇形金黄出炉炉头 + 日常口粮配方 + 早/午/晚双列口粮方砖）

private struct BreadBakeryTrayAtelierView: View {
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onSelectTask: (TaskItem) -> Void

    @ViewState private var showRecipeDrawer: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 7),
        GridItem(.flexible(), spacing: 7)
    ]

    var body: some View {
        let snap = store.breadBakerySnapshot
        let allEmpty = snap.morningTasks.isEmpty && snap.noonTasks.isEmpty && snap.eveningTasks.isEmpty

        VStack(alignment: .leading, spacing: 8) {
            // 1. 顶部「七片金黄出炉炉头」
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    SevenSliceGoldenLoafGraphic(
                        litSlices: snap.sliceLitCount,
                        isFullLoaf: snap.sliceLitCount >= 7,
                        palette: palette
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.sliceLitCount >= 7 ? "整条金黄出炉 · 麦香满炉" : "七片成条炉 · 已烤亮 \(snap.sliceLitCount) / 7 片")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.ink)
                        Text("最高连烤 \(snap.maxDailyStreak) 天 · 累计出炉 \(snap.totalBakedLoaves) 整条")
                            .font(.system(size: 9.8, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.inkSoft)
                    }

                    Spacer(minLength: 2)

                    Button {
                        HapticsEngine.tick()
                        showRecipeDrawer.toggle()
                    } label: {
                        Text(showRecipeDrawer ? "收起配方" : "+ 口粮配方")
                            .font(.system(size: 9.8, weight: .bold))
                            .foregroundStyle(palette.fruitCat(.bread))
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3.5)
                            .background(palette.fruitTone(.bread), in: Capsule())
                            .overlay(Capsule().strokeBorder(palette.fruitCat(.bread).opacity(0.45), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }

                if showRecipeDrawer || allEmpty {
                    HStack(spacing: 5) {
                        ForEach(BreadStaplePreset.allCases) { preset in
                            Button {
                                HapticsEngine.stamp()
                                _ = store.seedBreadStaplePreset(preset)
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("+ \(preset.title)")
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                        .lineLimit(1)
                                    Text(preset.batchLabel)
                                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.fruitCat(.bread))
                                }
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.trayBg.opacity(0.9), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(palette.line, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(9)
            .background(palette.card.opacity(0.88), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))

            // 2. 早炉 · 午炉 · 晚炉双列烘焙托盘
            if allEmpty {
                VStack(spacing: 5) {
                    FruitEmblemCanvas(kind: .bread, size: 22, mode: .flat, solo: true, palette: palette)
                    Text("今日烘焙托盘尚空 · 点击上方三款『口粮配方』一键铺盘，或拖任务入〔面包〕果袋")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ForEach(BreadOvenBatch.allCases) { batch in
                    let items = tasksForBatch(batch, in: snap)
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 5) {
                                Text(batch.title)
                                    .font(.system(size: 10.8, weight: .bold, design: .serif))
                                    .foregroundStyle(palette.fruitCat(.bread))
                                Text(batch.subtitle)
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                Spacer()
                                let bakedCount = items.filter { $0.status == .done }.count
                                Text("出炉 \(bakedCount)/\(items.count)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.inkSoft)
                            }

                            LazyVGrid(columns: columns, spacing: 7) {
                                ForEach(items) { breadTask in
                                    WarmBreadBakeTile(
                                        task: breadTask,
                                        store: store,
                                        timeZone: store.activeTimeZone,
                                        palette: palette,
                                        onLocateInList: { onSelectTask(breadTask) },
                                        onToggleBake: {
                                            store.toggleComplete(breadTask)
                                        },
                                        onErase: {
                                            store.deleteTaskWithEraser(breadTask)
                                        }
                                    )
                                }
                            }
                        }
                        .padding(9)
                        .background(palette.card.opacity(0.76), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
                    }
                }
            }
        }
    }

    private func tasksForBatch(_ batch: BreadOvenBatch, in snap: BreadBakerySnapshot) -> [TaskItem] {
        switch batch {
        case .morningOven: return snap.morningTasks
        case .noonOven: return snap.noonTasks
        case .eveningOven: return snap.eveningTasks
        }
    }
}

private struct SevenSliceGoldenLoafGraphic: View {
    let litSlices: Int
    let isFullLoaf: Bool
    let palette: OrchardPalette

    var body: some View {
        ZStack(alignment: .top) {
            if isFullLoaf {
                // 满 7 片散开微热气丝
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    for i in 0..<2 {
                        let bx = size.width * (i == 0 ? 0.36 : 0.64)
                        var wisp = Path()
                        wisp.move(to: CGPoint(x: bx, y: 10))
                        wisp.addCurve(
                            to: CGPoint(x: bx + (i == 0 ? -2 : 2), y: 1),
                            control1: CGPoint(x: bx - 4, y: 7),
                            control2: CGPoint(x: bx + 4, y: 4)
                        )
                        ctx.stroke(wisp, with: .color(palette.fruitCat(.bread).opacity(0.55)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                    }
                }
                .frame(width: 78, height: 11)
                .offset(y: -8)
            }

            HStack(spacing: 2.5) {
                ForEach(0..<7, id: \.self) { idx in
                    let isLit = idx < litSlices
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(isLit ? palette.fruitFill(.bread) : palette.fruitTone(.bread))
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(
                                    isLit ? palette.fruitDeep(.bread) : palette.fruitCat(.bread).opacity(0.45),
                                    lineWidth: 1.0
                                )
                        )
                        .frame(width: 8.5, height: 17)
                        .rotationEffect(.degrees(isFullLoaf ? Double(idx - 3) * 2.5 : 0), anchor: .bottom)
                }
            }
        }
        .padding(.top, isFullLoaf ? 4 : 0)
    }
}

private struct WarmBreadBakeTile: View {
    let task: TaskItem
    @ObservedObject var store: WorkspaceCoordinator
    let timeZone: TimeZone
    let palette: OrchardPalette
    let onLocateInList: () -> Void
    let onToggleBake: () -> Void
    let onErase: () -> Void

    @ViewState private var burstAt: Date? = nil
    @ViewState private var isHovered: Bool = false
    @ViewState private var showEditPopover: Bool = false

    private var clockLabel: String {
        guard let iso = task.effectiveISO,
              let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else {
            return "日常口粮"
        }
        let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
        if wp.hour == 0 && wp.minute == 0 { return "日常口粮" }
        return String(format: "%02d:%02d", wp.hour, wp.minute)
    }

    var body: some View {
        let isBaked = (task.status == .done)
        let isFutureBlocked = task.virtualOccurrence

        Button {
            guard !isFutureBlocked else { return }
            HapticsEngine.stamp()
            if !isBaked {
                burstAt = Date()
            }
            onToggleBake()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    FruitEmblemCanvas(
                        kind: .bread,
                        size: 18,
                        mode: isBaked ? .flat : .line,
                        solo: true,
                        palette: palette
                    )
                    .opacity(isFutureBlocked ? 0.48 : 1.0)
                    Spacer(minLength: 2)
                    Text(isBaked ? "已出炉 ✓" : clockLabel)
                        .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                        .foregroundStyle(isBaked ? palette.fruitCat(.bread) : palette.inkFaint)
                }

                Text(task.title)
                    .font(.system(size: 11.5, weight: isBaked ? .medium : .semibold))
                    .foregroundStyle(isBaked ? palette.inkSoft : palette.ink)
                    .strikethrough(isBaked, color: palette.inkFaint)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 4) {
                    if isFutureBlocked {
                        Text("未来排期 · 到日可烤")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    } else if let s = task.streak, s > 0 {
                        Text("连烤 \(s) 天")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.fruitCat(.bread))
                    } else {
                        Text(isBaked ? "金黄酥皮回温" : "点按烤熟出炉")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    }
                    Spacer()
                }
            }
            .padding(8.5)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .fill(
                        isBaked
                            ? palette.fruitTone(.bread).opacity(palette.isDark ? 0.52 : 0.85)
                            : palette.card.opacity(isHovered ? 0.96 : 0.86)
                    )
            )
            .overlay(
                FourFruitCompletionBurstOverlay(
                    startedAt: burstAt,
                    fruit: .bread,
                    isOverdueLemon: false,
                    palette: palette
                )
                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(
                        isBaked ? palette.fruitCat(.bread).opacity(0.65) : (isHovered ? palette.fruitCat(.bread) : palette.line),
                        style: StrokeStyle(lineWidth: isBaked ? 1.15 : 1, dash: isBaked ? [] : [4, 2.5])
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isFutureBlocked)
        .onHover { isHovered = $0 }
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            atelierTaskEditPopover(for: task, store: store, palette: palette) {
                showEditPopover = false
            }
        }
        .contextMenu {
            if !isFutureBlocked {
                Button(isBaked ? "撤回此次出炉" : "烤熟出炉") { onToggleBake() }
            }
            if !task.isSyntheticCompletionRow {
                Button("编辑果签…") { showEditPopover = true }
            }
            Button("在日签列表中定位") { onLocateInList() }
            Divider()
            Button("抹去此项口粮", role: .destructive) { onErase() }
        }
        .help(isFutureBlocked ? "未来循环实例不可提前勾选" : (isBaked ? "点击撤回此次出炉" : "单击烤熟出炉"))
    }
}

// MARK: - 4. 柠檬 · 鲜榨破冰台（全局酸度计 + 「切一刀 · 5 分钟破冰」+ 榨汁回甘）

private struct LemonPressIcebreakerAtelierView: View {
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onSelectTask: (TaskItem) -> Void

    var body: some View {
        let snap = store.lemonAciditySnapshot
        let meterRatio = min(1.0, Double(snap.totalAcidDegrees) / 24.0)

        VStack(alignment: .leading, spacing: 8) {
            // 1. 全局积酸度数计
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("全局酸度计 · \(snap.levelLabel)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(snap.totalAcidDegrees > 0 ? palette.fruitCat(.lemon) : palette.ink)
                    Spacer()
                    if !store.overdueTriageQueue.isEmpty {
                        Button {
                            HapticsEngine.snap()
                            store.isOverdueTriageOpen = true
                        } label: {
                            Text("3D 甩卡清酸")
                                .font(.system(size: 9.8, weight: .bold))
                                .foregroundStyle(palette.fruitCat(.lemon))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(palette.fruitTone(.lemon), in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon).opacity(0.5), lineWidth: 0.9))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 矢量酸度刻度槽
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.trayBg)
                        Capsule()
                            .fill(palette.fruitFill(.lemon))
                            .frame(width: snap.totalAcidDegrees == 0 ? 0 : max(12, w * CGFloat(meterRatio)))
                        Capsule()
                            .strokeBorder(palette.line, lineWidth: 0.8)
                    }
                }
                .frame(height: 7)

                Text(
                    snap.sourTaskCount == 0
                        ? "今日诸签皆鲜，无积压陈酸 · 保持从容节奏"
                        : "共 \(snap.sourTaskCount) 颗待榨柠檬 · 先切一刀做 5 分钟即可打破拖延阻力"
                )
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(palette.inkSoft)
            }
            .padding(9)
            .background(palette.card.opacity(0.88), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))

            // 2. 鲜榨破冰卡队列
            if snap.sortedSourTasks.isEmpty {
                VStack(spacing: 5) {
                    FruitEmblemCanvas(kind: .lemon, size: 22, mode: .flat, solo: true, palette: palette)
                    Text("0° 清甜回甘 · 当前没有任何逾期积压待办")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(palette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ForEach(snap.sortedSourTasks) { sourTask in
                    LemonIcebreakerCard(
                        task: sourTask,
                        subtasks: store.subtasksByParent[sourTask.id] ?? [],
                        store: store,
                        todayYMD: store.todayYMD,
                        timeZone: store.activeTimeZone,
                        palette: palette,
                        onLocateInList: { onSelectTask(sourTask) },
                        onSliceStarter: { startFocus in
                            _ = store.sliceLemonIcebreaker(sourTask, startFiveMinFocus: startFocus)
                        },
                        onToggleSubtask: { sub in
                            store.toggleComplete(sub)
                        },
                        onSqueezeComplete: {
                            store.toggleComplete(sourTask)
                        },
                        onDeferTomorrow: {
                            store.rescheduleTask(sourTask, dayOffsetFromToday: 1)
                        }
                    )
                }
            }
        }
    }
}

private struct LemonIcebreakerCard: View {
    let task: TaskItem
    let subtasks: [TaskItem]
    @ObservedObject var store: WorkspaceCoordinator
    let todayYMD: String
    let timeZone: TimeZone
    let palette: OrchardPalette
    let onLocateInList: () -> Void
    let onSliceStarter: (Bool) -> Void
    let onToggleSubtask: (TaskItem) -> Void
    let onSqueezeComplete: () -> Void
    let onDeferTomorrow: () -> Void

    private var overdueDays: Int {
        guard let effYMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: timeZone) else { return 0 }
        return max(0, TimeZoneHelper.diffDays(from: effYMD, to: todayYMD))
    }

    var body: some View {
        let acidDeg = overdueDays > 0 ? min(14, overdueDays) : 1
        let hasPendingSlice = subtasks.contains { $0.status == .pending }

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                FruitEmblemCanvas(kind: .lemon, size: 20, mode: .line, solo: true, palette: palette)
                AtelierInlineEditTitleButton(
                    task: task,
                    store: store,
                    palette: palette,
                    onLocateInList: { _ in onLocateInList() }
                ) {
                    Text(task.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(overdueDays > 0 ? "酸 \(overdueDays) 天 · \(acidDeg)°" : "待破冰 · 1°")
                    .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.fruitCat(.lemon))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(palette.fruitTone(.lemon), in: Capsule())
            }

            if !subtasks.isEmpty {
                VStack(alignment: .leading, spacing: 3.5) {
                    ForEach(subtasks) { sub in
                        HStack(spacing: 6) {
                            Button {
                                HapticsEngine.tick()
                                onToggleSubtask(sub)
                            } label: {
                                FruitEmblemCanvas(
                                    kind: .lemon,
                                    size: 14,
                                    mode: sub.status == .done ? .flat : .line,
                                    solo: true,
                                    tiny: true,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)

                            Text(sub.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(sub.status == .done ? palette.inkFaint : palette.inkSoft)
                                .strikethrough(sub.status == .done, color: palette.inkFaint)
                                .lineLimit(1)
                            Spacer()
                        }
                    }
                }
                .padding(.leading, 8)
                .padding(.vertical, 4)
                .background(palette.trayBg.opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
            }

            HStack(spacing: 6) {
                Button {
                    HapticsEngine.stamp()
                    onSliceStarter(hasPendingSlice)
                } label: {
                    Text(hasPendingSlice ? "开启 5m 破冰微专注" : "切一刀 · 5m 破冰")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.isDark ? Color(hex: "#1E1604") : palette.ink)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(palette.fruitFill(.lemon), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon), lineWidth: 0.9))
                }
                .buttonStyle(.plain)

                Button {
                    HapticsEngine.stamp()
                    onSqueezeComplete()
                } label: {
                    Text("当场榨汁划毕")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(palette.fruitTone(.lemon), in: Capsule())
                }
                .buttonStyle(.plain)

                Spacer(minLength: 2)

                Button("改期明日") {
                    HapticsEngine.tick()
                    onDeferTomorrow()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.inkSoft)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: OrchardRadius.m)
                    .fill(palette.card.opacity(0.88))
                LinearGradient(
                    colors: [palette.fruitFill(.lemon).opacity(min(0.26, Double(max(1, overdueDays)) * 0.04)), .clear],
                    startPoint: .leading,
                    endPoint: .center
                )
                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m))
            }
        )
        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
    }
}

// MARK: - 工坊内联点击标题原位编辑小笺（保持停留在当前微工坊，右键可跳转日签列表定位）

private struct AtelierInlineEditTitleButton<Label: View>: View {
    let task: TaskItem
    @ObservedObject var store: WorkspaceCoordinator
    let palette: OrchardPalette
    let onLocateInList: (TaskItem) -> Void
    @ViewBuilder let label: () -> Label

    @ViewState private var showEditPopover: Bool = false

    var body: some View {
        Button {
            guard !task.isSyntheticCompletionRow else { return }
            HapticsEngine.tick()
            showEditPopover = true
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showEditPopover, arrowEdge: .trailing) {
            atelierTaskEditPopover(for: task, store: store, palette: palette) {
                showEditPopover = false
            }
        }
        .contextMenu {
            if !task.isSyntheticCompletionRow {
                Button("编辑果签…") { showEditPopover = true }
            }
            Button("在日签列表中定位") { onLocateInList(task) }
        }
        .help("点击原位编辑果签（右键可在日签列表中定位）")
    }
}

@MainActor
private func atelierTaskEditPopover(
    for item: TaskItem,
    store: WorkspaceCoordinator,
    palette: OrchardPalette,
    onDismiss: @escaping () -> Void
) -> some View {
    TaskEditPopoverView(
        task: item,
        lists: store.lists,
        palette: palette,
        chainMembers: store.chainMembers(for: item),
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
            onDismiss()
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
            onDismiss()
        },
        onAppendChainContinuation: { contTitle in
            _ = store.appendContinuationTask(after: item, title: contTitle)
            onDismiss()
        },
        onUnlinkChain: {
            store.unlinkTaskFromChain(item)
            onDismiss()
        },
        onApplyServePreset: { preset in
            store.applyTennisServePreset(item, preset: preset)
            onDismiss()
        },
        onSave: { nextTitle, nextNotes, nextPrio, nextListID in
            store.updateTask(item, title: nextTitle, notes: nextNotes, listID: .some(nextListID), priority: nextPrio)
            onDismiss()
        },
        onReschedule: { offset in
            store.rescheduleTask(item, dayOffsetFromToday: offset)
            onDismiss()
        },
        onErase: {
            onDismiss()
            store.deleteTaskWithEraser(item)
        },
        onCancel: onDismiss
    )
}
