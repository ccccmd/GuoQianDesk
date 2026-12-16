import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 02：「果币入槽」3D 鎏金铜钱滑入竖向窄槽胶囊（采纳高赞热评：入槽后窄槽平滑变形点亮为 `✓` 完成印记！）。
/// 用于设置舱「单机数据一键合并上云」与日常「今日圆满收签」仪式，支持跟手拖动与单击自动滑入双触发。
public struct CoinSlotActionPill: View {
    public var promptText: String
    public var doneText: String
    public let palette: OrchardPalette
    public var isBusy: Bool = false
    public var onTriggered: () async -> Bool

    @ViewState private var progress: CGFloat = 0
    @ViewState private var coinInserting: Bool = false
    @ViewState private var slotMorphedToCheck: Bool = false
    @ViewState private var lastTick: Int = 0

    public init(
        promptText: String = "推动果币入匣 · 将单机数据合并上云",
        doneText: String = "已合并入云匣",
        palette: OrchardPalette,
        isBusy: Bool = false,
        onTriggered: @escaping () async -> Bool
    ) {
        self.promptText = promptText
        self.doneText = doneText
        self.palette = palette
        self.isBusy = isBusy
        self.onTriggered = onTriggered
    }

    private let coinSize: CGFloat = 30
    private let pillHeight: CGFloat = 38

    public var body: some View {
        GeometryReader { geo in
            let totalW = max(160, geo.size.width)
            let slotX = totalW - 22
            let travel = max(1, slotX - coinSize - 4)
            let coinX = 5 + progress * travel

            ZStack(alignment: .leading) {
                // 1. 深墨蓝 / 胡桃木内凹导轨胶囊（带上下反光斜角）
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: palette.isDark
                                ? [Color(hex: "#151A24"), Color(hex: "#1E2636")]
                                : [Color(hex: "#1E2738"), Color(hex: "#2B364B")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.black.opacity(0.35)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.1
                            )
                    )

                // 2. 轨道中央文案（随果币向右推进被沿途遮蔽，入槽后居中显现完成文案）
                if slotMorphedToCheck {
                    Text(doneText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "#F6D57A"))
                        .frame(maxWidth: .infinity)
                        .padding(.trailing, 18)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    Text(isBusy ? "正在同步入云匣…" : promptText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .padding(.leading, coinSize + 6)
                        .padding(.trailing, 28)
                        .mask(
                            HStack(spacing: 0) {
                                Color.clear.frame(width: min(totalW, coinX + coinSize * 0.55))
                                Color.black
                            }
                        )
                }

                // 3. 右侧金属切边竖向窄投币口 `|` ➔ 果币落入后弹性变形为翠金 `✓` 圆印！
                ZStack {
                    if slotMorphedToCheck {
                        Circle()
                            .fill(Color(hex: "#36B37E"))
                            .frame(width: 22, height: 22)
                            .overlay(
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                            )
                            .shadow(color: Color(hex: "#36B37E").opacity(0.5), radius: 5)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        ZStack {
                            Capsule()
                                .fill(Color.black.opacity(0.82))
                                .frame(width: 4.5, height: 22)
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color(hex: "#F6D57A").opacity(0.8), Color.white.opacity(0.3)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1
                                )
                                .frame(width: 5.5, height: 23)
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .position(x: slotX, y: pillHeight / 2)

                // 4. 左侧浮雕鎏金四果铜钱（抵达竖槽时绕 Y 轴作 82° 3D 侧转滑入缝隙消失！）
                if !slotMorphedToCheck {
                    EmbossedFruitGoldCoin(size: coinSize)
                        .rotation3DEffect(
                            .degrees(coinInserting ? 84 : Double(max(0, progress - 0.72) / 0.28) * 58),
                            axis: (x: 0, y: 1, z: 0),
                            perspective: 0.55
                        )
                        .scaleEffect(coinInserting ? 0.55 : 1.0)
                        .opacity(coinInserting ? 0.0 : 1.0)
                        .offset(x: coinInserting ? (slotX - coinSize * 0.5) : coinX)
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { val in
                                    guard !isBusy && !coinInserting else { return }
                                    let p = min(1, max(0, val.translation.width / travel))
                                    progress = p
                                    let step = Int(p * 8)
                                    if step != lastTick {
                                        lastTick = step
                                        HapticsEngine.tick()
                                    }
                                }
                                .onEnded { _ in
                                    guard !isBusy && !coinInserting else { return }
                                    if progress >= 0.78 {
                                        insertCoinAndRun()
                                    } else {
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                                            progress = 0
                                        }
                                    }
                                }
                        )
                        .onTapGesture {
                            guard !isBusy && !coinInserting else { return }
                            withAnimation(.easeInOut(duration: 0.26)) {
                                progress = 0.92
                            }
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 240_000_000)
                                insertCoinAndRun()
                            }
                        }
                        .help("向右滑入投币口（或单击果币自动滑入）")
                }
            }
        }
        .frame(height: pillHeight)
    }

    private func insertCoinAndRun() {
        HapticsEngine.snap()
        withAnimation(.easeIn(duration: 0.22)) {
            progress = 1.0
            coinInserting = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 210_000_000)
            let ok = await onTriggered()
            if ok {
                HapticsEngine.stamp()
                withAnimation(.spring(response: 0.34, dampingFraction: 0.65)) {
                    slotMorphedToCheck = true
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.8)) {
                slotMorphedToCheck = false
                coinInserting = false
                progress = 0
            }
        }
    }
}

private struct EmbossedFruitGoldCoin: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#FFE799"), Color(hex: "#E5AF39"), Color(hex: "#B57E18")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .strokeBorder(Color(hex: "#FFF7D6").opacity(0.85), lineWidth: 1.3)
                .padding(1)
            Circle()
                .strokeBorder(Color(hex: "#8E5E0B").opacity(0.55), lineWidth: 0.9)
                .padding(3.5)

            // 东方方孔圆钱微雕印记
            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                .fill(Color(hex: "#212A3B"))
                .frame(width: size * 0.27, height: size * 0.27)
                .overlay(
                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                        .strokeBorder(Color(hex: "#FFE799").opacity(0.85), lineWidth: 0.9)
                )
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.35), radius: 3, x: 1, y: 2)
    }
}
