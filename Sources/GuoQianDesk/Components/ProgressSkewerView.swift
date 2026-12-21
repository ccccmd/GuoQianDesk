import GuoQianDeskCore
import SwiftUI

/// 今日页头立体竹签进度串（1:1 对齐 `web/src/components/Fruit.tsx` 与 `AGENTS.md` `ProgressSkewer` 窗口与四槽竹节规矩）。
/// - 前段优先给今天出现的每一种果子各留一个位置，其余按顺序接上；
/// - 签尾固定预留 4 个竹节槽位（不画空心圈以免和无果素圈任务混淆；无折叠隐藏项时绝不画圆底 `·` 以免多读出一颗圈）；
/// - 新做完的那一颗果子飞落槽位时弹起并向外扩散一圈果色脉冲环；超过 4 颗时签尖前挂 `+N`。
public struct ProgressSkewerView: View {
    public let tasks: [TaskItem]
    public let arrivingKeys: Set<String>
    public let palette: OrchardPalette
    public var maxVisible: Int = 8
    public var orbSize: CGFloat = 24
    public var cardSize: CGSize = CGSize(width: 368, height: 364)
    public var onSelectTask: ((TaskItem) -> Void)?
    public var onOpenFruitAtelier: ((FruitKind) -> Void)?
    public var onTapSummaryCounter: (() -> Void)?
    public var onReportNextTailSlotNorm: ((Double, Double) -> Void)?
    public var onInteractiveHoverChanged: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isPosterHovered: Bool = false

    public init(
        tasks: [TaskItem],
        arrivingKeys: Set<String>,
        palette: OrchardPalette,
        maxVisible: Int = 8,
        orbSize: CGFloat = 24,
        cardSize: CGSize = CGSize(width: 368, height: 364),
        onSelectTask: ((TaskItem) -> Void)? = nil,
        onOpenFruitAtelier: ((FruitKind) -> Void)? = nil,
        onTapSummaryCounter: (() -> Void)? = nil,
        onReportNextTailSlotNorm: ((Double, Double) -> Void)? = nil,
        onInteractiveHoverChanged: ((Bool) -> Void)? = nil
    ) {
        self.tasks = tasks
        self.arrivingKeys = arrivingKeys
        self.palette = palette
        self.maxVisible = maxVisible
        self.orbSize = orbSize
        self.cardSize = cardSize
        self.onSelectTask = onSelectTask
        self.onOpenFruitAtelier = onOpenFruitAtelier
        self.onTapSummaryCounter = onTapSummaryCounter
        self.onReportNextTailSlotNorm = onReportNextTailSlotNorm
        self.onInteractiveHoverChanged = onInteractiveHoverChanged
    }

    private let tailSlotCount = 4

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
        let settledDoneCount = doneAll.filter { !arrivingKeys.contains("t-\($0.realTaskID)") }.count
        let windowed = tasks.count > maxVisible
        let pendingCap = max(1, maxVisible - tailSlotCount)
        let pendingShown = windowed ? Array(pendingAll.prefix(pendingCap)) : pendingAll
        let hiddenPendingCount = max(0, pendingAll.count - pendingShown.count)
        let doneShown = Array(doneAll.suffix(tailSlotCount))
        let tailSlots: [TaskItem?] = (0..<tailSlotCount).map { idx in
            idx < doneShown.count ? doneShown[idx] : nil
        }

        let targetTailSlotIndex = min(tailSlotCount - 1, doneShown.count)

        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                // 三层立体受光竹签杆（直接落在纸上，不套外盒）
                GeometryReader { geo in
                    let midY = geo.size.height / 2
                    let w = geo.size.width
                    Canvas { (ctx: inout GraphicsContext, _: CGSize) in
                        var core = Path()
                        core.move(to: CGPoint(x: 2, y: midY))
                        core.addLine(to: CGPoint(x: max(12, w - 7), y: midY))
                        ctx.stroke(core, with: .color(palette.stickCore), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))

                        var hi = Path()
                        hi.move(to: CGPoint(x: 3, y: midY - 1.1))
                        hi.addLine(to: CGPoint(x: max(12, w - 9), y: midY - 1.1))
                        ctx.stroke(hi, with: .color(palette.stickLight), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))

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
                            .contextMenu {
                                Button("定位「\(item.title)」") { onSelectTask?(item) }
                                if let fk = item.fruitKind, let openAtelier = onOpenFruitAtelier {
                                    Button("展卷进入「\(fk.label)」专属微工坊") { openAtelier(fk) }
                                }
                            }
                            .help("待办：\(item.title)（点击定位，右键直达果袋微工坊）")
                        }

                        if hiddenPendingCount > 0 {
                            Text("+\(hiddenPendingCount)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.inkSoft)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(palette.card, in: Capsule())
                                .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
                        } else if !pendingShown.isEmpty {
                            // 待办前段与签尾四槽之间仅用纤细竹签牌分隔，绝不画圆形胶囊以免误读为素圈任务
                            RoundedRectangle(cornerRadius: 1)
                                .fill(palette.stickDeep)
                                .frame(width: 2.2, height: 12)
                                .padding(.horizontal, 2)
                        }

                        ForEach(Array(tailSlots.enumerated()), id: \.offset) { slotIdx, slotTask in
                            Group {
                                if let item = slotTask {
                                    let arriving = arrivingKeys.contains("t-\(item.realTaskID)")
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
                                    .contextMenu {
                                        Button("定位「\(item.title)」") { onSelectTask?(item) }
                                        if let fk = item.fruitKind, let openAtelier = onOpenFruitAtelier {
                                            Button("展卷进入「\(fk.label)」专属微工坊") { openAtelier(fk) }
                                        }
                                    }
                                    .onHover { onInteractiveHoverChanged?($0) }
                                    .help("已完成：\(item.title)（点击定位，右键直达果袋微工坊）")
                                } else {
                                    // 签尾未亮槽位画成竹签上的立体竹节（绝不画空心圆）
                                    BambooNodeTick(palette: palette)
                                        .frame(width: 10, height: orbSize)
                                }
                            }
                            .background(
                                GeometryReader { slotGeo in
                                    Color.clear
                                        .onAppear {
                                            if slotIdx == targetTailSlotIndex {
                                                let f = slotGeo.frame(in: .named("StickerCardSpace"))
                                                if f.width > 0 && cardSize.width > 0 && cardSize.height > 0 {
                                                    onReportNextTailSlotNorm?(
                                                        Double(f.midX / cardSize.width),
                                                        Double(f.midY / cardSize.height)
                                                    )
                                                }
                                            }
                                        }
                                        .onChange(of: slotGeo.frame(in: .named("StickerCardSpace"))) { _, f in
                                            if slotIdx == targetTailSlotIndex && f.width > 0 && cardSize.width > 0 && cardSize.height > 0 {
                                                onReportNextTailSlotNorm?(
                                                    Double(f.midX / cardSize.width),
                                                    Double(f.midY / cardSize.height)
                                                )
                                            }
                                        }
                                }
                            )
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 12)
                }
            }

            if settledDoneCount > tailSlotCount {
                Text("+\(settledDoneCount - tailSlotCount)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.brand)
            }

            // 里程表滚轮数字计数 + 日课海报微标（提升可点击发现性）
            if let tapCounter = onTapSummaryCounter {
                Button {
                    HapticsEngine.tick()
                    tapCounter()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "doc.richtext")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(isPosterHovered ? palette.brand : palette.inkFaint)
                        HStack(spacing: 1.5) {
                            Text("\(settledDoneCount)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(settledDoneCount > 0 ? palette.brand : palette.inkSoft)
                                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(settledDoneCount)))
                                .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.84), value: settledDoneCount)
                            Text("/")
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(palette.inkFaint)
                            Text("\(tasks.count)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.inkFaint)
                        }
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(palette.card.opacity(isPosterHovered ? 0.96 : 0.80), in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(
                            isPosterHovered ? palette.brand.opacity(0.55) : palette.lineStrong.opacity(0.75),
                            lineWidth: 0.9
                        )
                    )
                }
                .buttonStyle(.plain)
                .onHover { h in
                    isPosterHovered = h
                    onInteractiveHoverChanged?(h)
                }
                .help("点击生成「今日宣纸日课 2x 海报」")
                .accessibilityLabel("今日进度：已完成 \(settledDoneCount) 项，共 \(tasks.count) 项，点击生成日课海报")
            } else {
                HStack(spacing: 1.5) {
                    Text("\(settledDoneCount)")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(settledDoneCount > 0 ? palette.brand : palette.inkSoft)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(settledDoneCount)))
                        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8), value: settledDoneCount)
                    Text("/")
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                    Text("\(tasks.count)")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("今日进度：已完成 \(settledDoneCount) 项，共 \(tasks.count) 项")
            }
        }
    }
}

private struct SkewerOrbNode: View {
    let task: TaskItem
    let isDone: Bool
    let orbSize: CGFloat
    let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var ringProgress: CGFloat? = nil

    var body: some View {
        ZStack {
            if let p = ringProgress {
                Circle()
                    .strokeBorder(
                        task.fruitKind.map { palette.fruitFill($0) } ?? palette.ink,
                        lineWidth: 1.8
                    )
                    .frame(width: orbSize * 1.28, height: orbSize * 1.28)
                    .scaleEffect(0.78 + p * 0.62)
                    .opacity(Double(max(0, 0.82 * (1.0 - p))))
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
            guard nowDone, !reduceMotion else { return }
            ringProgress = 0
            withAnimation(.easeOut(duration: 0.44)) {
                ringProgress = 1.0
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 460_000_000)
                ringProgress = nil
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
