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
    public var showWishCandleFlames: Bool = true
    public var allowContinuousAnimation: Bool = true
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
        showWishCandleFlames: Bool = true,
        allowContinuousAnimation: Bool = true,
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
        self.showWishCandleFlames = showWishCandleFlames
        self.allowContinuousAnimation = allowContinuousAnimation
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
        let pendingCap = max(1, maxVisible - tailSlotCount)
        let pendingShown = Array(pendingAll.prefix(pendingCap))
        let hiddenPendingCount = max(0, pendingAll.count - pendingShown.count)
        let doneShown = Array(doneAll.suffix(tailSlotCount))
        let tailSlots: [TaskItem?] = (0..<tailSlotCount).map { idx in
            idx < doneShown.count ? doneShown[idx] : nil
        }

        let targetTailSlotIndex = min(tailSlotCount - 1, doneShown.count)
        let hasLitCandle = showWishCandleFlames && doneShown.contains(where: { !arrivingKeys.contains("t-\($0.realTaskID)") })

        HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                // 三层立体受光竹签杆（直接落在纸上，不套外盒；直接使用 Canvas size，兼容 ImageRenderer 离屏导出）
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    let midY = size.height / 2
                    let w = size.width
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
                .frame(height: orbSize + 4)

                if tasks.isEmpty {
                    // 严守 `AGENTS.md`：一根落在纸上的净竹签（绝不套白底胶囊盒），仅在签尾安静呈现 4 枚立体竹节
                    HStack(spacing: 4) {
                        Spacer(minLength: 16)
                        ForEach(0..<tailSlotCount, id: \.self) { _ in
                            BambooNodeTick(palette: palette)
                                .frame(width: 10, height: orbSize)
                        }
                    }
                    .padding(.trailing, 12)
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
                            .orchardContextPopover(palette: palette) { dismiss in
                                skewerOrbMenu(for: item, dismiss: dismiss)
                            }
                            .onHover { onInteractiveHoverChanged?($0) }
                            .help("待办：\(item.title)（点击定位，右键打开快捷菜单）")
                        }

                        if hiddenPendingCount > 0 {
                            Text("+\(hiddenPendingCount)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.inkSoft)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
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
                                            showCandleFlame: showWishCandleFlames && !arriving,
                                            allowContinuousAnimation: allowContinuousAnimation,
                                            orbSize: orbSize,
                                            palette: palette
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .orchardContextPopover(palette: palette) { dismiss in
                                        skewerOrbMenu(for: item, dismiss: dismiss)
                                    }
                                    .onHover { onInteractiveHoverChanged?($0) }
                                    .help("已完成：\(item.title)（点击定位，右键打开快捷菜单）")
                                } else {
                                    // 签尾未亮槽位画成竹签上的立体竹节（绝不画空心圆）
                                    BambooNodeTick(palette: palette)
                                        .frame(width: 10, height: orbSize)
                                }
                            }
                            .background {
                                if let reportSlot = onReportNextTailSlotNorm {
                                    GeometryReader { slotGeo in
                                        Color.clear
                                            .onAppear {
                                                if slotIdx == targetTailSlotIndex {
                                                    let f = slotGeo.frame(in: .named("StickerCardSpace"))
                                                    if f.width > 0 && cardSize.width > 0 && cardSize.height > 0 {
                                                        reportSlot(
                                                            Double(f.midX / cardSize.width),
                                                            Double(f.midY / cardSize.height)
                                                        )
                                                    }
                                                }
                                            }
                                            .onChange(of: slotGeo.frame(in: .named("StickerCardSpace"))) { _, f in
                                                if slotIdx == targetTailSlotIndex && f.width > 0 && cardSize.width > 0 && cardSize.height > 0 {
                                                    reportSlot(
                                                        Double(f.midX / cardSize.width),
                                                        Double(f.midY / cardSize.height)
                                                    )
                                                }
                                            }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 10)
                }
            }

            if settledDoneCount > tailSlotCount {
                Text("+\(settledDoneCount - tailSlotCount)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.brand)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            // 里程表滚轮数字计数 + 日课海报微标（提升可点击发现性）
            if let tapCounter = onTapSummaryCounter {
                Button {
                    HapticsEngine.tick()
                    tapCounter()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.2, weight: .bold))
                            .foregroundStyle(isPosterHovered ? palette.onBrand : palette.brand)
                            .frame(width: 13.5, height: 13.5)
                            .background(
                                isPosterHovered ? palette.brand : palette.brandSoft,
                                in: RoundedRectangle(cornerRadius: 3, style: .continuous)
                            )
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
                            isPosterHovered
                                ? palette.brand.opacity(0.65)
                                : (palette.isFestiveGilded ? palette.goldAccent.opacity(0.75) : palette.lineStrong.opacity(0.75)),
                            lineWidth: 0.95
                        )
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .onHover { h in
                    isPosterHovered = h
                    onInteractiveHoverChanged?(h)
                }
                .help("点击生成今日完成小结图")
                .accessibilityLabel("今日进度：已完成 \(settledDoneCount) 项，共 \(tasks.count) 项，点击生成今日完成小结图")
            } else {
                HStack(spacing: 1.5) {
                    Text("\(settledDoneCount)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(settledDoneCount > 0 ? palette.brand : palette.inkSoft)
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(settledDoneCount)))
                        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8), value: settledDoneCount)
                    Text("/")
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                    Text("\(tasks.count)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("今日进度：已完成 \(settledDoneCount) 项，共 \(tasks.count) 项")
            }
        }
        .padding(.top, hasLitCandle ? 4 : 0)
    }

    @ViewBuilder
    private func skewerOrbMenu(for item: TaskItem, dismiss: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(item.title)
                .font(.system(size: 10.5, weight: .bold, design: .serif))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.top, 2)

            OrchardHairline(palette: palette, opacity: 0.72)

            OrchardMenuRow("在列表中查看", systemImage: "scope", palette: palette) {
                dismiss()
                onSelectTask?(item)
            }
            if let fk = item.fruitKind, let openAtelier = onOpenFruitAtelier {
                OrchardMenuRow(
                    "查看「\(fk.roleTag)」看板",
                    systemImage: "sparkles.rectangle.stack",
                    accentTint: palette.fruitCat(fk),
                    palette: palette
                ) {
                    dismiss()
                    openAtelier(fk)
                }
            }
        }
        .padding(7)
        .frame(width: 184)
    }
}

private struct SkewerOrbNode: View {
    let task: TaskItem
    let isDone: Bool
    var showCandleFlame: Bool = false
    var allowContinuousAnimation: Bool = true
    let orbSize: CGFloat
    let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var ringProgress: CGFloat? = nil
    @ViewState private var flameSway: Bool = false
    @ViewState private var arrivalStampScale: CGFloat = 1.0
    @ViewState private var isHovered: Bool = false

    var body: some View {
        ZStack {
            if let fruit = task.fruitKind {
                FruitEmblemCanvas(
                    kind: fruit,
                    size: orbSize,
                    mode: isDone ? .flat : .line,
                    solo: true,
                    tiny: orbSize < 19,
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
        .frame(width: orbSize, height: orbSize)
        .overlay {
            if let p = ringProgress {
                if let fk = task.fruitKind {
                    // 果子任务落签：果色圆环向外扩散
                    Circle()
                        .strokeBorder(palette.fruitFill(fk), lineWidth: 1.8)
                        .frame(width: orbSize * 1.28, height: orbSize * 1.28)
                        .scaleEffect(0.78 + p * 0.62)
                        .opacity(Double(max(0, 0.82 * (1.0 - p))))
                        .allowsHitTesting(false)
                } else {
                    // 无果任务落印：墨色方章震波环（严守 `AGENTS.md`：墨印走盖章 + 墨环，绝不用金圈或朱砂圆）
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(palette.ink, lineWidth: 1.7)
                        .frame(width: orbSize * 1.18, height: orbSize * 1.18)
                        .rotationEffect(.degrees(-6))
                        .scaleEffect(0.82 + p * 0.54)
                        .opacity(Double(max(0, 0.78 * (1.0 - p))))
                        .allowsHitTesting(false)
                }
            }
        }
        .overlay(alignment: .top) {
            // 「许愿烛签」：置于 overlay 内零布局抖动；遵循零瓦特待机与安静省电开关，被遮挡或省电态自动静止为温润暖金静态微焰
            if isDone && showCandleFlame {
                TinyWishCandleFlame()
                    .frame(width: 6.5, height: 8.8)
                    .rotationEffect(.degrees((allowContinuousAnimation && !reduceMotion) ? (flameSway ? 5.5 : -5.5) : 0), anchor: .bottom)
                    .offset(y: -5.0)
                    .allowsHitTesting(false)
                    .onAppear {
                        guard allowContinuousAnimation && !reduceMotion else { return }
                        withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                            flameSway = true
                        }
                    }
                    .onChange(of: allowContinuousAnimation) { _, canAnim in
                        if canAnim && !reduceMotion {
                            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                                flameSway = true
                            }
                        } else {
                            var tx = Transaction()
                            tx.disablesAnimations = true
                            withTransaction(tx) {
                                flameSway = false
                            }
                        }
                    }
            }
        }
        .scaleEffect((isDone ? 1.0 : 0.96) * arrivalStampScale * (isHovered && !reduceMotion ? 1.08 : 1.0))
        .onHover { isHovered = $0 }
        .onChange(of: isDone) { _, nowDone in
            guard nowDone, !reduceMotion else { return }
            ringProgress = 0
            // 果子从下方弹起（0.84 -> 1.0），无果墨印从上方重锤压下（1.30 -> 1.0）
            arrivalStampScale = (task.fruitKind == nil) ? 1.30 : 0.84
            withAnimation(.spring(response: 0.28, dampingFraction: task.fruitKind == nil ? 0.78 : 0.58)) {
                arrivalStampScale = 1.0
            }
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

private struct TinyWishCandleFlame: View {
    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let midX = size.width * 0.5
            let botY = size.height
            var outer = Path()
            outer.move(to: CGPoint(x: midX, y: botY))
            outer.addQuadCurve(to: CGPoint(x: midX, y: 0.5), control: CGPoint(x: 0, y: size.height * 0.55))
            outer.addQuadCurve(to: CGPoint(x: midX, y: botY), control: CGPoint(x: size.width, y: size.height * 0.55))
            outer.closeSubpath()
            ctx.fill(
                outer,
                with: .linearGradient(
                    Gradient(colors: [Color(hex: "#FFF099"), Color(hex: "#F29B2E")]),
                    startPoint: CGPoint(x: midX, y: 0),
                    endPoint: CGPoint(x: midX, y: botY)
                )
            )

            var core = Path()
            core.move(to: CGPoint(x: midX, y: botY - 0.8))
            core.addQuadCurve(to: CGPoint(x: midX, y: size.height * 0.36), control: CGPoint(x: midX - 1.6, y: size.height * 0.68))
            core.addQuadCurve(to: CGPoint(x: midX, y: botY - 0.8), control: CGPoint(x: midX + 1.6, y: size.height * 0.68))
            core.closeSubpath()
            ctx.fill(core, with: .color(Color.white.opacity(0.92)))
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
