import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 04：半透明磨砂宣纸果袋「悬停扇形探卡」。
/// - 糖葫芦 / 网球 / 面包 / 柠檬 四个分类切换钮做成带半透明前袋唇的磨砂小果袋；
/// - 鼠标悬停在任一果袋上时，袋内前 2~3 张微缩待办纸卡按 `-8° / 0° / +9°` 物理弹簧向上扇形探出，不点击即可偷看该果篮里的待办。
public struct FrostedBasketPocketBar: View {
    public let lists: [TaskList]
    public let totalTaskCount: Int
    public let activeFilter: WorkspaceCoordinator.BasketFilter
    public let palette: OrchardPalette
    public let previewProvider: (FruitKind) -> [TaskItem]
    public let onSelectFilter: (WorkspaceCoordinator.BasketFilter) -> Void

    public init(
        lists: [TaskList],
        totalTaskCount: Int,
        activeFilter: WorkspaceCoordinator.BasketFilter,
        palette: OrchardPalette,
        previewProvider: @escaping (FruitKind) -> [TaskItem],
        onSelectFilter: @escaping (WorkspaceCoordinator.BasketFilter) -> Void
    ) {
        self.lists = lists
        self.totalTaskCount = totalTaskCount
        self.activeFilter = activeFilter
        self.palette = palette
        self.previewProvider = previewProvider
        self.onSelectFilter = onSelectFilter
    }

    public var body: some View {
        HStack(spacing: 5) {
            // 「全部」总签卡
            Button {
                HapticsEngine.tick()
                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                    onSelectFilter(.all)
                }
            } label: {
                let selected = (activeFilter == .all)
                HStack(spacing: 3) {
                    Text("全部")
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                    if totalTaskCount > 0 {
                        Text("\(totalTaskCount)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .opacity(0.8)
                    }
                }
                .foregroundStyle(selected ? palette.onBrand : palette.inkSoft)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .fill(selected ? palette.brand : palette.card.opacity(0.75))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(selected ? palette.brand : palette.line, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            // 四果半透明磨砂果袋（悬停扇形探出待办小笺）
            ForEach(FruitKind.allCases) { fruit in
                let count = lists.first(where: { $0.kind.fruit == fruit })?.pending_count ?? 0
                let isSelected = (activeFilter == .fruit(fruit))
                SingleFrostedPocket(
                    fruit: fruit,
                    count: count,
                    isSelected: isSelected,
                    palette: palette,
                    previewTasks: previewProvider(fruit)
                ) {
                    HapticsEngine.tick()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        onSelectFilter(isSelected ? .all : .fruit(fruit))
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
    let palette: OrchardPalette
    let previewTasks: [TaskItem]
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    var body: some View {
        ZStack(alignment: .top) {
            // 悬停时从果袋上方扇形散开的微缩待办纸卡
            if isHovered && !previewTasks.isEmpty {
                FanOutMiniCardsOverlay(
                    fruit: fruit,
                    tasks: previewTasks,
                    palette: palette
                )
                .offset(y: -46)
                .transition(.scale(scale: 0.72, anchor: .bottom).combined(with: .opacity))
                .zIndex(30)
            }

            Button(action: action) {
                HStack(spacing: 3.5) {
                    // 标签位的果子一律实色 flat（严守 `AGENTS.md`）
                    FruitEmblemCanvas(kind: fruit, size: 14, mode: .flat, solo: true, palette: palette)
                    Text(fruit.label)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if count > 0 {
                        Text("\(count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(fruit == .lemon ? palette.fruitCat(.lemon) : (isSelected ? palette.ink : palette.inkFaint))
                    }
                }
                .foregroundStyle(isSelected ? palette.ink : palette.inkSoft)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    ZStack(alignment: .top) {
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .fill(isSelected ? palette.fruitTone(fruit) : palette.card.opacity(isHovered ? 0.94 : 0.72))
                        // 磨砂果袋顶部微折边高光线
                        Capsule()
                            .fill(Color.white.opacity(palette.isDark ? 0.14 : 0.65))
                            .frame(height: 1.2)
                            .padding(.horizontal, 5)
                            .padding(.top, 2)
                    }
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(
                            isSelected ? palette.fruitCat(fruit) : (isHovered ? palette.lineStrong : palette.line),
                            lineWidth: isSelected ? 1.25 : 1
                        )
                )
                .scaleEffect(isHovered ? 1.03 : 1.0)
            }
            .buttonStyle(.plain)
        }
        .onHover { hovering in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                isHovered = hovering
            }
        }
    }
}

private struct FanOutMiniCardsOverlay: View {
    let fruit: FruitKind
    let tasks: [TaskItem]
    let palette: OrchardPalette

    private let angles: [Double] = [-7.5, 0.0, 8.0]
    private let xOffsets: [CGFloat] = [-10, 0, 10]

    var body: some View {
        ZStack {
            ForEach(Array(tasks.prefix(3).enumerated().reversed()), id: \.element.id) { idx, item in
                let angle = angles[min(angles.count - 1, idx)]
                let dx = xOffsets[min(xOffsets.count - 1, idx)]
                let dy = CGFloat(idx) * -5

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
                .frame(width: 112, alignment: .leading)
                .background(palette.cardRaised.opacity(0.96), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.fruitCat(fruit).opacity(0.45), lineWidth: 0.9)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.42 : 0.14), radius: 5, y: 2)
                .rotationEffect(.degrees(angle), anchor: .bottom)
                .offset(x: dx, y: dy)
            }
        }
        .allowsHitTesting(false)
    }
}
