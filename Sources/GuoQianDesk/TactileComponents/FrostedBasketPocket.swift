import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 04：半透明磨砂宣纸果袋「悬停扇形探卡」。
/// - 糖葫芦 / 网球 / 面包 / 柠檬 四个分类切换钮做成带半透明前袋唇的磨砂小果袋；
/// - 计数与当前选中日任务列表严格同源同口径（`全部` == 各果篮之和 + 无果待办）；
/// - 鼠标悬停在任一果袋上时，袋内前 2~3 张微缩待办纸卡按物理弹簧向上扇形探出，且边缘果袋自动向窗口内侧微移锚点避免越界裁切。
public struct FrostedBasketPocketBar: View {
    public let countsByFruit: [FruitKind: Int]
    public let totalTaskCount: Int
    public let activeFilter: WorkspaceCoordinator.BasketFilter
    public let palette: OrchardPalette
    public let previewProvider: (FruitKind) -> [TaskItem]
    public var cardSize: CGSize = CGSize(width: 404, height: 576)
    public var dragSession: StickerDragSession?
    public let onSelectFilter: (WorkspaceCoordinator.BasketFilter, Double, Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pocketLiquidNS
    @ViewState private var liquidScaleX: CGFloat = 1.0
    @ViewState private var liquidScaleY: CGFloat = 1.0
    @ViewState private var allPillNormCenter: CGPoint = CGPoint(x: 0.12, y: 0.48)
    @ViewState private var isAllHovered: Bool = false

    public init(
        countsByFruit: [FruitKind: Int],
        totalTaskCount: Int,
        activeFilter: WorkspaceCoordinator.BasketFilter,
        palette: OrchardPalette,
        cardSize: CGSize = CGSize(width: 404, height: 576),
        dragSession: StickerDragSession? = nil,
        previewProvider: @escaping (FruitKind) -> [TaskItem],
        onSelectFilter: @escaping (WorkspaceCoordinator.BasketFilter, Double, Double) -> Void
    ) {
        self.countsByFruit = countsByFruit
        self.totalTaskCount = totalTaskCount
        self.activeFilter = activeFilter
        self.palette = palette
        self.cardSize = cardSize
        self.dragSession = dragSession
        self.previewProvider = previewProvider
        self.onSelectFilter = onSelectFilter
    }

    private func triggerLiquidStretch() {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.09)) {
            liquidScaleX = 1.06
            liquidScaleY = 0.95
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                liquidScaleX = 1.0
                liquidScaleY = 1.0
            }
        }
    }

    public var body: some View {
        HStack(spacing: 5) {
            // 「全部」总签卡
            Button {
                HapticsEngine.tick()
                triggerLiquidStretch()
                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                    onSelectFilter(.all, Double(allPillNormCenter.x), Double(allPillNormCenter.y))
                }
            } label: {
                let selected = (activeFilter == .all)
                HStack(spacing: 2.5) {
                    Text("全部")
                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if totalTaskCount > 0 {
                        Text("\(totalTaskCount)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .opacity(0.88)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .foregroundStyle(selected ? palette.onBrand : (isAllHovered ? palette.ink : palette.inkSoft))
                .padding(.horizontal, 7.5)
                .frame(height: 28)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .fill(isAllHovered ? palette.cardRaised : palette.card.opacity(0.78))
                        if selected {
                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                .fill(palette.brand)
                                .scaleEffect(x: liquidScaleX, y: liquidScaleY)
                                .matchedGeometryEffect(id: "activeBasketLiquid", in: pocketLiquidNS)
                        }
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(selected ? palette.brand : (isAllHovered ? palette.lineStrong : palette.line), lineWidth: 1)
                )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .onHover { isAllHovered = $0 }
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            let f = geo.frame(in: .named("StickerCardSpace"))
                            if cardSize.width > 0 && cardSize.height > 0 {
                                allPillNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                            }
                        }
                        .onChange(of: geo.frame(in: .named("StickerCardSpace"))) { _, f in
                            if cardSize.width > 0 && cardSize.height > 0 {
                                allPillNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                            }
                        }
                }
            )

            // 四果半透明磨砂果袋（悬停扇形探出 3D 全息待办小笺，支持拖入果袋即赋性）
            ForEach(FruitKind.allCases) { fruit in
                let count = countsByFruit[fruit] ?? 0
                let isSelected = (activeFilter == .fruit(fruit))
                SingleFrostedPocket(
                    fruit: fruit,
                    count: count,
                    isSelected: isSelected,
                    isDropHovered: dragSession?.hoveredBasketFruit == fruit,
                    liquidNamespace: pocketLiquidNS,
                    liquidScaleX: liquidScaleX,
                    liquidScaleY: liquidScaleY,
                    cardSize: cardSize,
                    dragSession: dragSession,
                    palette: palette,
                    previewTasks: previewProvider(fruit)
                ) { nx, ny in
                    HapticsEngine.tick()
                    triggerLiquidStretch()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.84)) {
                        onSelectFilter(isSelected ? .all : .fruit(fruit), nx, ny)
                    }
                }
            }
        }
        .zIndex(20)
    }
}

private struct SingleFrostedPocket: View {
    let fruit: FruitKind
    let count: Int
    let isSelected: Bool
    let isDropHovered: Bool
    let liquidNamespace: Namespace.ID
    let liquidScaleX: CGFloat
    let liquidScaleY: CGFloat
    let cardSize: CGSize
    let dragSession: StickerDragSession?
    let palette: OrchardPalette
    let previewTasks: [TaskItem]
    let action: (Double, Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    @ViewState private var showFanPreview: Bool = false
    @ViewState private var hoverToken: Int = 0
    @ViewState private var hoverNormX: Double = 0.5
    @ViewState private var pocketNormCenter: CGPoint = CGPoint(x: 0.5, y: 0.48)

    /// 基于实时口袋中心坐标与宿主窗口宽度动态钳制扇形探卡偏移，确保 368pt 与 404pt 窗口下左右绝不越界裁切
    private var fanHorizontalGuardOffset: CGFloat {
        let w = max(320, cardSize.width)
        let centerX = pocketNormCenter.x * w
        let halfFan: CGFloat = 76
        if centerX - halfFan < 14 {
            return (14 + halfFan) - centerX
        }
        if centerX + halfFan > w - 14 {
            return (w - 14 - halfFan) - centerX
        }
        return 0
    }

    var body: some View {
        ZStack(alignment: .top) {
            if showFanPreview && !previewTasks.isEmpty {
                FanOutMiniCardsOverlay(
                    fruit: fruit,
                    tasks: previewTasks,
                    hoverNormX: hoverNormX,
                    palette: palette
                )
                .offset(x: fanHorizontalGuardOffset, y: -44)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.78, anchor: .bottom).combined(with: .opacity))
                .zIndex(2)
            }

            Button {
                action(Double(pocketNormCenter.x), Double(pocketNormCenter.y))
            } label: {
                HStack(spacing: 2.5) {
                    // 标签位的果子一律实色 flat（严守 `AGENTS.md`，哪怕计数是 0），文字直接展示直白用途（项目/习惯/日常/逾期）
                    FruitEmblemCanvas(kind: fruit, size: 13.5, mode: .flat, solo: true, tiny: true, palette: palette)
                    Text(fruit.roleTag)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(fruit == .lemon ? palette.fruitCat(.lemon) : (isSelected ? palette.ink : palette.inkFaint))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .foregroundStyle(isSelected ? palette.ink : palette.inkSoft)
                .padding(.horizontal, 4.5)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .fill(palette.card.opacity(isHovered ? 0.96 : 0.80))
                        if isSelected {
                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                .fill(palette.fruitTone(fruit))
                                .scaleEffect(x: liquidScaleX, y: liquidScaleY)
                                .matchedGeometryEffect(id: "activeBasketLiquid", in: liquidNamespace)
                        }
                        // 半透明弧形袋口缝线折唇（令扇形预览卡从袋唇后方物理滑出）
                        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                            var lip = Path()
                            lip.move(to: CGPoint(x: 4, y: 2.5))
                            lip.addQuadCurve(
                                to: CGPoint(x: size.width - 4, y: 2.5),
                                control: CGPoint(x: size.width * 0.5, y: 5.2)
                            )
                            ctx.stroke(
                                lip,
                                with: .color(Color.white.opacity(palette.isDark ? 0.18 : 0.72)),
                                style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                            )
                        }
                    }
                )
                .overlay(
                    Group {
                        if isDropHovered {
                            MagneticDropTargetHalo(color: palette.fruitCat(fruit), cornerRadius: OrchardRadius.s)
                        } else {
                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                .strokeBorder(
                                    isSelected ? palette.fruitCat(fruit) : (isHovered ? palette.lineStrong : palette.line),
                                    lineWidth: isSelected ? 1.25 : 1
                                )
                        }
                    }
                )
                .scaleEffect(isDropHovered ? 1.045 : ((isHovered && !reduceMotion) ? 1.015 : 1.0))
            }
            .buttonStyle(.plain)
            .zIndex(3)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            let f = geo.frame(in: .named("StickerCardSpace"))
                            dragSession?.registerBasketPocket(fruit, frame: f)
                            if cardSize.width > 0 && cardSize.height > 0 {
                                pocketNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                            }
                        }
                        .onChange(of: geo.frame(in: .named("StickerCardSpace"))) { _, f in
                            dragSession?.registerBasketPocket(fruit, frame: f)
                            if cardSize.width > 0 && cardSize.height > 0 {
                                pocketNormCenter = CGPoint(x: f.midX / cardSize.width, y: f.midY / cardSize.height)
                            }
                        }
                        .onDisappear {
                            dragSession?.unregisterBasketPocket(fruit)
                        }
                }
            )
            .help("\(fruit.roleTag)（\(fruit.label)图标）：\(fruit.motto)")
            .accessibilityLabel("\(fruit.roleTag)清单，待办 \(count) 项")
        }
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                hoverNormX = min(1.0, max(0.0, Double(pt.x / 68.0)))
                if !isHovered {
                    hoverToken += 1
                    let token = hoverToken
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72)) {
                        isHovered = true
                    }
                    // 延迟 450ms 才弹出扇形预览卡，避免鼠标从日历移向列表途经此处时频繁挡住上方日历
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        if isHovered && hoverToken == token {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.76)) {
                                showFanPreview = true
                            }
                        }
                    }
                }
            case .ended:
                hoverToken += 1
                withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.80)) {
                    isHovered = false
                    showFanPreview = false
                }
            }
        }
    }
}

private struct FanOutMiniCardsOverlay: View {
    let fruit: FruitKind
    let tasks: [TaskItem]
    let hoverNormX: Double
    let palette: OrchardPalette

    private var angles: [Double] {
        fruit == .lemon ? [-10.0, -3.5, 3.0] : [-7.5, 0.0, 7.5]
    }

    private var xOffsets: [CGFloat] {
        fruit == .lemon ? [-14, -5, 3] : [-10, 0, 10]
    }

    var body: some View {
        let tiltY = (hoverNormX - 0.5) * 14.0
        ZStack {
            ForEach(Array(tasks.prefix(3).enumerated().reversed()), id: \.element.id) { idx, item in
                let angle = angles[min(angles.count - 1, idx)]
                let dx = xOffsets[min(xOffsets.count - 1, idx)]
                let dy = CGFloat(idx) * -5.5

                HStack(spacing: 4) {
                    Circle()
                        .fill(palette.fruitFill(fruit))
                        .frame(width: 4.5, height: 4.5)
                    Text(item.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .frame(width: 116, alignment: .leading)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(palette.cardRaised.opacity(0.97))
                        // 3D 全息斜向鎏金扫光带
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: max(0, hoverNormX - 0.25)),
                                .init(color: palette.rimSheen.opacity(0.24), location: min(1, max(0, hoverNormX))),
                                .init(color: .clear, location: min(1, hoverNormX + 0.25))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.fruitCat(fruit).opacity(0.48), lineWidth: 0.9)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.16), radius: 6, y: 2.5)
                .rotationEffect(.degrees(angle), anchor: .bottom)
                .rotation3DEffect(.degrees(tiltY), axis: (x: -0.2, y: 1, z: 0), perspective: 0.5)
                .offset(x: dx, y: dy)
            }
        }
        .allowsHitTesting(false)
    }
}
