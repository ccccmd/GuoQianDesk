import Foundation
import GuoQianDeskCore
import SwiftUI

/// 「宋锦封签」六色自适应黄铜细齿拉链番茄专注舱：
/// - 告别单一军绿布料，随当前六色东方文房主题自动织出檀褐/秘青/苔松/宫绛/乌金/青金宋锦纹理；
/// - 整个拉开态提示槽与拉锁头均支持单击或向右拉动开合，黄铜链齿沿 V 形锁喉逐颗交错咬合。
public struct ZipperFocusCapsule: View {
    public let isLocked: Bool
    @ObservedObject public var focusSession: FocusSessionStore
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
    @ViewState private var closeHovered: Bool = false
    @ViewState private var curtainHovered: Bool = false
    @ViewState private var pillHovered: Bool = false

    public init(
        isLocked: Bool,
        focusSession: FocusSessionStore,
        durationMinutes: Int,
        palette: OrchardPalette,
        onToggleLock: @escaping (Bool) -> Void,
        onOpenIncenseCurtain: (() -> Void)? = nil,
        onShrinkToPill: (() -> Void)? = nil,
        onCollapseIdleBar: (() -> Void)? = nil
    ) {
        self.isLocked = isLocked
        self.focusSession = focusSession
        self.durationMinutes = durationMinutes
        self.palette = palette
        self.onToggleLock = onToggleLock
        self.onOpenIncenseCurtain = onOpenIncenseCurtain
        self.onShrinkToPill = onShrinkToPill
        self.onCollapseIdleBar = onCollapseIdleBar
    }

    private var remainingSeconds: Int {
        focusSession.remainingSeconds
    }

    private var effectiveProgress: CGFloat {
        isDragging ? dragProgress : (isLocked ? 1.0 : 0.0)
    }

    private var formattedCountdown: String {
        let m = remainingSeconds / 60
        let s = remainingSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    private func toggleZipperTap() {
        let next = !isLocked
        HapticsEngine.snap()
        withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82)) {
            onToggleLock(next)
        }
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(150, geo.size.width)
            let h = geo.size.height
            let pullW: CGFloat = 28
            let travel = max(1, w - pullW - 13)
            let zipperX = 5 + effectiveProgress * travel
            let sliderCenter = zipperX + pullW * 0.45

            ZStack(alignment: .leading) {
                // 1. 底层温润凹槽内衬（整条提示槽均可单击启动专注，兑现「向右拉动或点击」文案承诺）
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [palette.recessedTop, palette.recessedBottom],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .contentShape(Capsule())
                    .onTapGesture {
                        if !isLocked {
                            toggleZipperTap()
                        }
                    }

                // 2. 拉开态提示语与宣纸方钮收起键
                HStack(spacing: 4) {
                    Spacer(minLength: 26)
                    Text("向右拉动或点击 · 开始 \(durationMinutes) 分钟专注")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .allowsHitTesting(false)
                    Spacer(minLength: 4)
                    if !isLocked, let collapseIdle = onCollapseIdleBar {
                        Button {
                            HapticsEngine.tick()
                            collapseIdle()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(closeHovered ? palette.ink : palette.inkSoft)
                                .frame(width: 19, height: 19)
                                .background(
                                    closeHovered ? palette.cardRaised : palette.card.opacity(0.82),
                                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                        .strokeBorder(closeHovered ? palette.lineStrong : palette.line, lineWidth: 0.85)
                                )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { closeHovered = $0 }
                        .padding(.trailing, 5)
                        .help("收起专注栏")
                    }
                }
                .frame(maxWidth: .infinity)

                // 3. 已合拢侧的六色自适应宋锦织物层（V 形锁喉渐合遮罩 + 静态斜向经纬细纹）
                ZStack {
                    LinearGradient(
                        colors: [palette.focusBrocadeTop, palette.focusBrocadeBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    SongBrocadeWeaveOverlay(ink: palette.focusBrocadeInk)
                }
                .clipShape(Capsule())
                .mask(
                    Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                        guard effectiveProgress > 0.005 else { return }
                        if effectiveProgress >= 0.985 {
                            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                            return
                        }
                        let throatTip = min(size.width, sliderCenter + 4)
                        let lipX = min(size.width, sliderCenter + 18)
                        var p = Path()
                        p.move(to: .zero)
                        p.addLine(to: CGPoint(x: lipX, y: 0))
                        p.addLine(to: CGPoint(x: throatTip, y: size.height * 0.5))
                        p.addLine(to: CGPoint(x: lipX, y: size.height))
                        p.addLine(to: CGPoint(x: 0, y: size.height))
                        p.closeSubpath()
                        ctx.fill(p, with: .color(.white))
                    }
                )
                .allowsHitTesting(false)

                // 4. 动态几何交错咬合黄铜链齿 Canvas（带布带夹边线）
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    let midY = size.height / 2
                    let brassLight = Color(hex: "#F3D999")
                    let brassDeep = Color(hex: "#B89047")

                    // 已咬合侧的一线细铜骨
                    if sliderCenter > 14 {
                        var seam = Path()
                        seam.move(to: CGPoint(x: 12, y: midY))
                        seam.addLine(to: CGPoint(x: min(size.width - 12, sliderCenter), y: midY))
                        ctx.stroke(seam, with: .color(brassLight.opacity(0.32)), lineWidth: 1.1)
                    }

                    var x: CGFloat = 12
                    var idx = 0
                    while x < size.width - 12 {
                        let dist = x - sliderCenter
                        if dist > 0 && effectiveProgress >= 0.985 {
                            x += 3.5
                            idx += 1
                            continue
                        }
                        let isTop = idx.isMultiple(of: 2)
                        if dist <= 0 {
                            // 咬合后细微交错铜齿
                            let ty = isTop ? (midY - 1.35) : (midY - 0.55)
                            let toothRect = CGRect(x: x, y: ty, width: 2.3, height: 1.9)
                            ctx.fill(
                                Path(roundedRect: toothRect, cornerRadius: 0.5),
                                with: .color((isTop ? brassLight : brassDeep).opacity(0.42))
                            )
                        } else {
                            let norm = min(1.0, dist / 24.0)
                            let spread = norm * (size.height * 0.29)
                            let ty = isTop ? (midY - 2.0 - spread) : (midY + 0.1 + spread)
                            let toothRect = CGRect(x: x, y: ty, width: 2.5, height: 2.0)
                            ctx.fill(
                                Path(roundedRect: toothRect, cornerRadius: 0.6),
                                with: .color(isTop ? brassLight : brassDeep)
                            )
                        }
                        x += 3.5
                        idx += 1
                    }
                }
                .allowsHitTesting(false)

                // 4.5 已合拢宋锦面上的乌漆泥金铭牌 + 「沉浸」焚香幕 / 「小窗」灵动浮囊入口
                HStack(spacing: 5) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(palette.fruitFill(.tennis))
                            .frame(width: 6, height: 6)
                        Text("专注 · \(formattedCountdown)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.focusBrocadeInk)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(palette.focusBrocadePlaque)
                            .overlay(Capsule().strokeBorder(Color(hex: "#F3D999").opacity(0.45), lineWidth: 0.85))
                    )

                    if isLocked, let openIncense = onOpenIncenseCurtain {
                        Button {
                            HapticsEngine.snap()
                            openIncense()
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text("全屏")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            .foregroundStyle(Color(hex: "#FFE7A3"))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Color.black.opacity(curtainHovered ? 0.38 : 0.24),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    Color(hex: "#F3D999").opacity(curtainHovered ? 0.78 : 0.45),
                                    lineWidth: 0.85
                                )
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { curtainHovered = $0 }
                        .help("打开专注倒计时画面")
                    }

                    if isLocked, let toPill = onShrinkToPill {
                        Button {
                            HapticsEngine.snap()
                            toPill()
                        } label: {
                            Text("小窗")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.focusBrocadeInk)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(
                                    Color.black.opacity(pillHovered ? 0.34 : 0.20),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        palette.focusBrocadeInk.opacity(pillHovered ? 0.55 : 0.26),
                                        lineWidth: 0.8
                                    )
                                )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { pillHovered = $0 }
                        .help("缩小为桌面迷你专注计时条")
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
                    .strokeBorder(palette.lineStrong.opacity(0.72), lineWidth: 1)
                    .allowsHitTesting(false)

                // 6. 拉丝黄铜竹节拉锁头（拉动时吊环随方向微摆）
                BrassZipperSliderKnob(width: pullW, height: h - 6, isDragging: isDragging)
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
                        toggleZipperTap()
                    }
                    .help(isLocked ? "向左拉开或点击即可结束专注" : "向右拉动或点击即可开始专注")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isLocked ? "专注计时中，剩余 \(formattedCountdown)，点击结束" : "开始 \(durationMinutes) 分钟专注")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                onToggleLock(!isLocked)
            }
        }
        .frame(height: 30)
    }
}

private struct SongBrocadeWeaveOverlay: View {
    let ink: Color

    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            var weave = Path()
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                weave.move(to: CGPoint(x: x, y: 0))
                weave.addLine(to: CGPoint(x: x + size.height * 0.75, y: size.height))
                x += 7
            }
            ctx.stroke(weave, with: .color(ink.opacity(0.06)), lineWidth: 0.7)
        }
        .drawingGroup()
    }
}

private struct BrassZipperSliderKnob: View {
    let width: CGFloat
    let height: CGFloat
    var isDragging: Bool = false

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
                        .strokeBorder(Color.white.opacity(0.62), lineWidth: 0.8)
                )
                .overlay(
                    Capsule()
                        .fill(Color(hex: "#5E4319"))
                        .frame(width: 2.2, height: height * 0.48)
                )

            Capsule()
                .strokeBorder(Color(hex: "#DFBA70"), lineWidth: 2)
                .frame(width: width * 0.34, height: height * 0.52)
                .rotationEffect(.degrees(isDragging ? -10 : 0), anchor: .leading)
                .animation(.easeOut(duration: 0.14), value: isDragging)
        }
        .shadow(color: Color.black.opacity(0.28), radius: 2.5, x: 1, y: 1.5)
    }
}
