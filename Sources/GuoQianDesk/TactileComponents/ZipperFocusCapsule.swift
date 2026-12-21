import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 03：「封签」黄铜细齿拉链番茄专注舱。
/// - 向右拉动拉锁（或单击拉头），上下张开的黄铜链齿在拉头处逐颗物理咬合为一条平整中心金属线；
/// - 已合拢的织物面实时揭幕 `专注封签中 · MM:SS` 倒计时（并同步至 macOS 顶部菜单栏状态文字）；
/// - 完整支持 VoiceOver 读屏无障碍与「减弱动态效果」降级。
public struct ZipperFocusCapsule: View {
    public let isLocked: Bool
    public let remainingSeconds: Int
    public let durationMinutes: Int
    public let palette: OrchardPalette
    public var onToggleLock: (Bool) -> Void
    public var onOpenIncenseCurtain: (() -> Void)?
    public var onShrinkToPill: (() -> Void)?
    public var onCollapseIdleBar: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var dragProgress: CGFloat = 0
    @ViewState private var isDragging: Bool = false
    @ViewState private var lastToothTick: Int = 0

    public init(
        isLocked: Bool,
        remainingSeconds: Int,
        durationMinutes: Int,
        palette: OrchardPalette,
        onToggleLock: @escaping (Bool) -> Void,
        onOpenIncenseCurtain: (() -> Void)? = nil,
        onShrinkToPill: (() -> Void)? = nil,
        onCollapseIdleBar: (() -> Void)? = nil
    ) {
        self.isLocked = isLocked
        self.remainingSeconds = remainingSeconds
        self.durationMinutes = durationMinutes
        self.palette = palette
        self.onToggleLock = onToggleLock
        self.onOpenIncenseCurtain = onOpenIncenseCurtain
        self.onShrinkToPill = onShrinkToPill
        self.onCollapseIdleBar = onCollapseIdleBar
    }

    private var effectiveProgress: CGFloat {
        isDragging ? dragProgress : (isLocked ? 1.0 : 0.0)
    }

    private var formattedCountdown: String {
        let m = remainingSeconds / 60
        let s = remainingSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(150, geo.size.width)
            let h = geo.size.height
            let pullW: CGFloat = 28
            let travel = max(1, w - pullW - 13)
            let zipperX = 5 + effectiveProgress * travel
            let closedMaskW = effectiveProgress >= 0.98 ? w : min(w, zipperX + pullW * 0.5)

            ZStack(alignment: .leading) {
                // 1. 底层温润茶麻内衬（杜绝未开启专注时高饱和红棕条抢走全屏视觉重心）
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: palette.isDark
                                ? [Color(hex: "#2D2721"), Color(hex: "#221D19")]
                                : [Color(hex: "#EAE1D1"), Color(hex: "#DCD0BC")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // 2. 拉开态提示语与收起钮
                HStack(spacing: 4) {
                    Spacer(minLength: 24)
                    Text("拉上黄铜封签 · 开启 \(durationMinutes)m 专注")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                    Spacer(minLength: 4)
                    if !isLocked, let collapseIdle = onCollapseIdleBar {
                        Button {
                            HapticsEngine.tick()
                            collapseIdle()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(palette.inkFaint)
                                .frame(width: 18, height: 18)
                                .background(palette.card.opacity(0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(.trailing, 6)
                        .help("收起拉链专注舱")
                    }
                }
                .frame(maxWidth: .infinity)

                // 3. 已合拢侧的橄榄青茶亚麻布面
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: palette.isDark
                                ? [Color(hex: "#39482A"), Color(hex: "#2B371F")]
                                : [Color(hex: "#586B3B"), Color(hex: "#47582E")],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle().frame(width: closedMaskW)
                            Spacer(minLength: 0)
                        }
                    )

                // 4. 动态几何咬合黄铜链齿 Canvas
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    let midY = size.height / 2
                    let sliderCenter = zipperX + pullW * 0.45
                    let brassLight = Color(hex: "#F3D999")
                    let brassDeep = Color(hex: "#B89047")

                    var x: CGFloat = 12
                    var idx = 0
                    while x < size.width - 12 {
                        let dist = x - sliderCenter
                        if dist > 0 && effectiveProgress >= 0.98 {
                            x += 3.6
                            idx += 1
                            continue
                        }
                        let spread: CGFloat
                        if dist <= 0 {
                            spread = 0
                        } else {
                            let norm = min(1.0, dist / 26.0)
                            spread = norm * (size.height * 0.30)
                        }
                        let isTop = idx.isMultiple(of: 2)
                        let ty = isTop ? (midY - 2.1 - spread) : (midY + 0.3 + spread)
                        let toothRect = CGRect(x: x, y: ty, width: 2.6, height: 2.0)
                        ctx.fill(
                            Path(roundedRect: toothRect, cornerRadius: 0.6),
                            with: .color(isTop ? brassLight : brassDeep)
                        )
                        x += 3.6
                        idx += 1
                    }
                }
                .allowsHitTesting(false)

                // 4.5 已合拢织物面上的精致皮牌倒计时徽章 + 「守炉」焚香幕 / 「浮囊」迷你胶囊入口
                HStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(hex: "#CFDC5A"))
                            .frame(width: 6, height: 6)
                        Text("专注 · \(formattedCountdown)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(hex: "#F8F5EC"))
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(palette.isDark ? Color(hex: "#28331D") : Color(hex: "#42522B"))
                            .overlay(Capsule().strokeBorder(Color(hex: "#F3D999").opacity(0.38), lineWidth: 0.8))
                    )

                    if isLocked, let openIncense = onOpenIncenseCurtain {
                        Button {
                            HapticsEngine.snap()
                            openIncense()
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text("守炉")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: "#FFE7A3"))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.24), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: "#F3D999").opacity(0.45), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .help("展开「宋式焚香」26节点可破风拨烟流体专注幕")
                    }

                    if isLocked, let toPill = onShrinkToPill {
                        Button {
                            HapticsEngine.snap()
                            toPill()
                        } label: {
                            Text("浮囊")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(Color(hex: "#F8F5EC"))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.20), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .help("收缩为 186×38 迷你燃香灵动浮囊")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.trailing, 24)
                .mask(
                    HStack(spacing: 0) {
                        Rectangle().frame(width: min(w, max(0, zipperX - 4)))
                        Spacer(minLength: 0)
                    }
                )

                // 5. 外框边线
                Capsule()
                    .strokeBorder(palette.lineStrong.opacity(0.65), lineWidth: 1)

                // 6. 拉丝黄铜竹节拉锁头
                BrassZipperSliderKnob(width: pullW, height: h - 6)
                    .offset(x: zipperX)
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { val in
                                if !isDragging {
                                    isDragging = true
                                    dragProgress = isLocked ? 1.0 : 0.0
                                }
                                let startBase: CGFloat = isLocked ? travel : 0
                                let p = min(1, max(0, (startBase + val.translation.width) / travel))
                                dragProgress = p
                                let tooth = Int(p * 14)
                                if tooth != lastToothTick {
                                    lastToothTick = tooth
                                    HapticsEngine.tick()
                                }
                            }
                            .onEnded { _ in
                                let targetLock = dragProgress >= 0.55
                                withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.80)) {
                                    dragProgress = targetLock ? 1.0 : 0.0
                                    isDragging = false
                                }
                                HapticsEngine.snap()
                                if targetLock != isLocked {
                                    onToggleLock(targetLock)
                                }
                            }
                    )
                    .onTapGesture {
                        let next = !isLocked
                        HapticsEngine.snap()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82)) {
                            onToggleLock(next)
                        }
                    }
                    .help(isLocked ? "向左拉开封签（或单击结束专注）" : "向右拉上封签（或单击开启专注计时）")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isLocked ? "番茄专注封签中，剩余 \(formattedCountdown)，激活以结束" : "拉上黄铜封签，开启 \(durationMinutes) 分钟番茄专注")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                onToggleLock(!isLocked)
            }
        }
        .frame(height: 30)
    }
}

private struct BrassZipperSliderKnob: View {
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 1) {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#F8E5B4"), Color(hex: "#C79D52"), Color(hex: "#9B7432")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: width * 0.62, height: height)
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.6), lineWidth: 0.8)
                )
                .overlay(
                    Capsule()
                        .fill(Color(hex: "#5E4319"))
                        .frame(width: 2.2, height: height * 0.48)
                )

            Capsule()
                .strokeBorder(Color(hex: "#DFBA70"), lineWidth: 2)
                .frame(width: width * 0.34, height: height * 0.52)
        }
        .shadow(color: Color.black.opacity(0.28), radius: 2.5, x: 1, y: 1.5)
    }
}
