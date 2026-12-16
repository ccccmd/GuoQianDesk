import GuoQianDeskCore
import SwiftUI

/// 今日页头立体竹签进度串（1:1 对齐 `web/src/components/Fruit.tsx` 的 `ProgressSkewer` 窗口与竹节规则）。
/// - 前段优先给今天出现的每一种果子各留一个位置，其余按顺序接上；
/// - 签尾固定预留竹节槽位（不画空圈以免和无果素圈任务混淆），新做完的果子飞落槽位时弹起并震开果色光环；
/// - 右侧计数搭载里程表滚轮翻牌过渡。
public struct ProgressSkewerView: View {
    public let tasks: [TaskItem]
    public let arrivingKeys: Set<String>
    public let palette: OrchardPalette
    public var maxVisible: Int = 8
    public var orbSize: CGFloat = 24
    public var onSelectTask: ((TaskItem) -> Void)?

    public init(
        tasks: [TaskItem],
        arrivingKeys: Set<String>,
        palette: OrchardPalette,
        maxVisible: Int = 8,
        orbSize: CGFloat = 24,
        onSelectTask: ((TaskItem) -> Void)? = nil
    ) {
        self.tasks = tasks
        self.arrivingKeys = arrivingKeys
        self.palette = palette
        self.maxVisible = maxVisible
        self.orbSize = orbSize
        self.onSelectTask = onSelectTask
    }

    private let tailSlotCount = 3

    private var pendingOrdered: [TaskItem] {
        let pending = tasks.filter { $0.status == .pending }
        var seen = Set<String>()
        var leads: [TaskItem] = []
        var rest: [TaskItem] = []
        for item in pending {
            let key = item.fruitKind?.rawValue ?? "plain"
            if !seen.contains(key) {
                seen.insert(key)
                leads.append(item)
            } else {
                rest.append(item)
            }
        }
        leads.sort { ($0.fruitKind?.sortRank ?? 99) < ($1.fruitKind?.sortRank ?? 99) }
        return leads + rest
    }

    private var doneOrdered: [TaskItem] {
        tasks
            .filter { $0.status == .done }
            .sorted { ($0.completed_at ?? "") < ($1.completed_at ?? "") }
    }

    public var body: some View {
        let pendingAll = pendingOrdered
        let doneAll = doneOrdered
        let settledDoneCount = doneAll.filter { !arrivingKeys.contains("t-\($0.id)") }.count
        let windowed = tasks.count > maxVisible
        let pendingCap = max(1, maxVisible - tailSlotCount)
        let pendingShown = windowed ? Array(pendingAll.prefix(pendingCap)) : pendingAll
        let hiddenPendingCount = max(0, pendingAll.count - pendingShown.count)
        let doneShown = Array(doneAll.suffix(tailSlotCount))
        let tailSlots: [TaskItem?] = windowed
            ? (0..<tailSlotCount).map { idx in idx < doneShown.count ? doneShown[idx] : nil }
            : doneShown.map { Optional($0) }

        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                // 三层立体受光竹签杆
                GeometryReader { geo in
                    let midY = geo.size.height / 2
                    let w = geo.size.width
                    Canvas { ctx, _ in
                        // 竹签主杆
                        var core = Path()
                        core.move(to: CGPoint(x: 2, y: midY))
                        core.addLine(to: CGPoint(x: max(12, w - 7), y: midY))
                        ctx.stroke(core, with: .color(palette.stickCore), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))

                        // 竹签受光高光边
                        var hi = Path()
                        hi.move(to: CGPoint(x: 3, y: midY - 1.1))
                        hi.addLine(to: CGPoint(x: max(12, w - 9), y: midY - 1.1))
                        ctx.stroke(hi, with: .color(palette.stickLight), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))

                        // 竹签尖头
                        var tip = Path()
                        tip.move(to: CGPoint(x: max(12, w - 9), y: midY - 1.7))
                        tip.addLine(to: CGPoint(x: max(14, w - 1), y: midY))
                        tip.addLine(to: CGPoint(x: max(12, w - 9), y: midY + 1.7))
                        tip.closeSubpath()
                        ctx.fill(tip, with: .color(palette.stickDeep))
                    }
                }
                .frame(height: orbSize + 4)

                if tasks.isEmpty {
                    Text("今日竹签尚空 · 在下方记第一颗果子")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 2)
                        .background(palette.card.opacity(0.86), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.line, lineWidth: 1))
                        .padding(.leading, 8)
                } else {
                    HStack(spacing: 3) {
                        ForEach(pendingShown) { item in
                            Button {
                                onSelectTask?(item)
                            } label: {
                                SkewerOrbNode(
                                    task: item,
                                    isDone: false,
                                    orbSize: orbSize,
                                    palette: palette
                                )
                            }
                            .buttonStyle(.plain)
                            .help("待办：\(item.title)")
                        }

                        if hiddenPendingCount > 0 || (!pendingShown.isEmpty && !doneShown.isEmpty) {
                            Text(hiddenPendingCount > 0 ? "+\(hiddenPendingCount)" : "·")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.inkSoft)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(palette.card, in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
                        }

                        ForEach(Array(tailSlots.enumerated()), id: \.offset) { idx, slotTask in
                            if let item = slotTask {
                                let arriving = arrivingKeys.contains("t-\(item.id)")
                                Button {
                                    onSelectTask?(item)
                                } label: {
                                    SkewerOrbNode(
                                        task: item,
                                        isDone: !arriving,
                                        orbSize: orbSize,
                                        palette: palette
                                    )
                                }
                                .buttonStyle(.plain)
                                .help("已完成：\(item.title)")
                            } else {
                                // 签尾空槽画成竹签上的立体竹节（绝不画空心圆，避免和素圈任务混淆）
                                BambooNodeTick(palette: palette)
                                    .frame(width: 10, height: orbSize)
                            }
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                }
            }

            if doneAll.count > tailSlotCount {
                Text("+\(max(0, settledDoneCount - tailSlotCount))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.brand)
            }

            // 里程表滚轮数字计数
            HStack(spacing: 1.5) {
                Text("\(settledDoneCount)")
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(settledDoneCount > 0 ? palette.brand : palette.inkSoft)
                    .contentTransition(.numericText(value: Double(settledDoneCount)))
                    .animation(.spring(response: 0.32, dampingFraction: 0.8), value: settledDoneCount)
                Text("/")
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
                Text("\(tasks.count)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
            }
        }
    }
}

private struct SkewerOrbNode: View {
    let task: TaskItem
    let isDone: Bool
    let orbSize: CGFloat
    let palette: OrchardPalette

    @ViewState private var pulseRing: Bool = false

    var body: some View {
        ZStack {
            if pulseRing {
                Circle()
                    .strokeBorder(
                        task.fruitKind.map { palette.fruitFill($0) } ?? palette.ink,
                        lineWidth: 1.8
                    )
                    .frame(width: orbSize * 1.32, height: orbSize * 1.32)
                    .scaleEffect(pulseRing ? 1.24 : 0.8)
                    .opacity(pulseRing ? 0 : 0.75)
            }

            if let fruit = task.fruitKind {
                FruitEmblemCanvas(
                    kind: fruit,
                    size: orbSize,
                    mode: isDone ? .flat : .line,
                    solo: true,
                    palette: palette
                )
            } else {
                PlainRingOrStampView(
                    size: orbSize * 0.88,
                    isDone: isDone,
                    customColorHex: task.list?.color,
                    palette: palette
                )
            }
        }
        .scaleEffect(isDone ? 1.0 : 0.96)
        .onChange(of: isDone) { _, nowDone in
            guard nowDone else { return }
            pulseRing = false
            withAnimation(.spring(response: 0.34, dampingFraction: 0.62)) {
                pulseRing = true
            }
        }
    }
}

private struct BambooNodeTick: View {
    let palette: OrchardPalette

    var body: some View {
        ZStack {
            Capsule()
                .fill(palette.stickDeep)
                .frame(width: 3.5, height: 9.5)
            Capsule()
                .fill(palette.stickLight)
                .frame(width: 1.4, height: 7.5)
                .offset(x: -0.6)
        }
    }
}
