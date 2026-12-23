import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 02：「果币入槽」3D 鎏金铜钱滑入竖向窄槽胶囊（入槽后窄槽弹性变形点亮为 `✓` 完成印记）。
/// 轨道配色融合「四果铺」胡桃松烟墨漆质感，支持跟手拖动、单击自动滑入及无障碍按钮动作。
public struct CoinSlotActionPill: View {
    public var promptText: String
    public var doneText: String
    public let palette: OrchardPalette
    public var isBusy: Bool = false
    public var onTriggered: () async -> Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var progress: CGFloat = 0
    @ViewState private var coinInserting: Bool = false
    @ViewState private var slotMorphedToCheck: Bool = false
    @ViewState private var lastTick: Int = 0

    public init(
        promptText: String = "向右滑动 · 将本地数据合并到云端",
        doneText: String = "本地数据已合并至云端",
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
                // 1. 松烟大漆 / 青金夜漆内凹导轨胶囊
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: palette.style == .indigoStarlight
                                ? [Color(hex: "#121E38"), Color(hex: "#0A1122")]
                                : (palette.isDark
                                    ? [Color(hex: "#211B16"), Color(hex: "#171310")]
                                    : [Color(hex: "#312820"), Color(hex: "#231C16")]),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color(hex: "#F6D57A").opacity(0.32), Color.black.opacity(0.42)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.05
                            )
                    )

                // 2. 轨道中央文案
                if slotMorphedToCheck {
                    Text(doneText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "#F6D57A"))
                        .frame(maxWidth: .infinity)
                        .padding(.trailing, 18)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                } else {
                    Text(isBusy ? "正在合并到云端…" : promptText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(hex: "#F5EFE4").opacity(0.92))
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

                // 3. 右侧黄铜切边竖向窄投币口 `|` ➔ 果币落入后弹性变形为青玉 `✓` 圆印
                ZStack {
                    if slotMorphedToCheck {
                        Circle()
                            .fill(palette.statusJadeFill)
                            .frame(width: 22, height: 22)
                            .overlay(
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(palette.onStatusJade)
                            )
                            .shadow(color: palette.statusJade.opacity(0.42), radius: 5)
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    } else {
                        ZStack {
                            Capsule()
                                .fill(Color.black.opacity(0.84))
                                .frame(width: 4.5, height: 22)
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color(hex: "#F6D57A").opacity(0.85), Color.white.opacity(0.28)],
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

                // 4. 左侧浮雕鎏金四果铜钱
                if !slotMorphedToCheck {
                    EmbossedFruitGoldCoin(size: coinSize)
                        .rotation3DEffect(
                            .degrees(reduceMotion ? 0 : (coinInserting ? 84 : Double(max(0, progress - 0.72) / 0.28) * 58)),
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
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.76)) {
                                            progress = 0
                                        }
                                    }
                                }
                        )
                        .onTapGesture {
                            triggerAutoInsert()
                        }
                        .help("向右滑动或点击圆钮，将本地数据合并到云端")
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(promptText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                triggerAutoInsert()
            }
        }
        .frame(height: pillHeight)
    }

    private func triggerAutoInsert() {
        guard !isBusy && !coinInserting else { return }
        if reduceMotion {
            insertCoinAndRun()
            return
        }
        withAnimation(.easeInOut(duration: 0.24)) {
            progress = 0.92
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            insertCoinAndRun()
        }
    }

    private func insertCoinAndRun() {
        HapticsEngine.snap()
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.20)) {
            progress = 1.0
            coinInserting = true
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: reduceMotion ? 60_000_000 : 200_000_000)
            let ok = await onTriggered()
            if ok {
                HapticsEngine.stamp()
                withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.65)) {
                    slotMorphedToCheck = true
                }
                try? await Task.sleep(nanoseconds: 1_800_000_000)
            }
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.8)) {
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

            RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                .fill(Color(hex: "#2A211A"))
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
