import Foundation
import GuoQianDeskCore
import SwiftUI

/// 26 节点三层弹簧阻尼水墨青烟物理求解器（引用类型封装，帧步进零 SwiftUI 视图树重排开销）：
/// - 光标划过烟带 `76pt` 半径内时，指针瞬时速度矢量实时化作气旋将青烟劈开、卷曲推散；
/// - 光标移开后，三缕水墨青烟在弹簧恢复力与上升对流作用下悠然重新聚拢袅袅上升。
@MainActor
final class IncenseSmokeField {
    static let nodeCount = 26
    static let ribbonCount = 3

    private var dx: [[Double]] = Array(
        repeating: Array(repeating: 0.0, count: IncenseSmokeField.nodeCount),
        count: IncenseSmokeField.ribbonCount
    )
    private var vx: [[Double]] = Array(
        repeating: Array(repeating: 0.0, count: IncenseSmokeField.nodeCount),
        count: IncenseSmokeField.ribbonCount
    )
    private var lastStepTime: TimeInterval = 0
    private var cursorPos: CGPoint?
    private var cursorVelX: Double = 0
    private var lastCursorTime: TimeInterval = 0

    init() {
        // 预热 22 步流体对流，令首帧与 2x 离屏渲染即呈现自然舒展的三缕袅袅水墨青烟
        let baseNow = Date().timeIntervalSinceReferenceDate - 22.0 * 0.033
        for step in 0..<22 {
            let t = baseNow + Double(step) * 0.033
            _ = stepAndSample(now: t, origin: CGPoint(x: 200, y: 260), topY: 16)
        }
    }

    func updateCursor(_ pt: CGPoint?) {
        let now = Date().timeIntervalSinceReferenceDate
        if let newPt = pt {
            if let oldPt = cursorPos {
                let dt = max(0.008, now - lastCursorTime)
                let rawVx = Double(newPt.x - oldPt.x) / dt
                cursorVelX = cursorVelX * 0.55 + min(900.0, max(-900.0, rawVx)) * 0.45
            }
            cursorPos = newPt
            lastCursorTime = now
        } else {
            cursorPos = nil
            cursorVelX = 0
        }
    }

    func stepAndSample(now: TimeInterval, origin: CGPoint, topY: CGFloat) -> [[CGPoint]] {
        let dt: Double
        if lastStepTime == 0 {
            dt = 1.0 / 30.0
        } else {
            dt = min(0.05, max(0.005, now - lastStepTime))
        }
        lastStepTime = now

        // 若光标停止移动超过 90ms，风速平滑衰减
        if now - lastCursorTime > 0.09 {
            cursorVelX *= 0.82
        }

        let spanH = max(40.0, Double(origin.y - topY))
        var allPoints: [[CGPoint]] = []

        for r in 0..<Self.ribbonCount {
            let phase = Double(r) * 1.45
            let ribbonSpread = Double(r - 1) * 5.5
            var pts: [CGPoint] = []
            pts.reserveCapacity(Self.nodeCount)

            // 根节点锚定在香头火星处
            dx[r][0] = 0
            vx[r][0] = 0

            for i in 1..<Self.nodeCount {
                let frac = Double(i) / Double(Self.nodeCount - 1)
                let nodeY = Double(origin.y) - spanH * frac

                // 1. 自然袅袅上升正弦风场（越往上摆幅越舒展）
                let naturalSway = (Foundation.sin(now * 1.35 - frac * 5.2 + phase) * 14.0
                    + Foundation.cos(now * 0.88 - frac * 3.4 - phase * 0.7) * 7.5) * Foundation.pow(frac, 0.85)
                    + ribbonSpread * frac

                // 2. 向上对流传递（下层节点的偏移向高处漂移）
                let advectedTarget = naturalSway * 0.62 + dx[r][i - 1] * 0.38

                // 3. 弹簧恢复力
                var force = (advectedTarget - dx[r][i]) * 11.5

                // 4. 鼠标破风气旋排斥 + 速度横向吹拂（半径 76pt）
                if let cPt = cursorPos {
                    let curX = Double(origin.x) + dx[r][i]
                    let distX = curX - Double(cPt.x)
                    let distY = nodeY - Double(cPt.y)
                    let dist = Foundation.hypot(distX, distY)
                    let windRadius = 76.0
                    if dist < windRadius {
                        let falloff = Foundation.pow(1.0 - dist / windRadius, 1.8)
                        let radialSign = distX >= 0 ? 1.0 : -1.0
                        let radialPush = radialSign * 420.0 * falloff
                        let windSweep = cursorVelX * 1.35 * falloff
                        // 气旋涡流切向扰动
                        let swirl = (distY / windRadius) * 210.0 * falloff * (r == 1 ? -1.0 : 1.0)
                        force += radialPush + windSweep + swirl
                    }
                }

                vx[r][i] = (vx[r][i] + force * dt) * Foundation.pow(0.14, dt)
                dx[r][i] = min(135.0, max(-135.0, dx[r][i] + vx[r][i] * dt))
            }

            for i in 0..<Self.nodeCount {
                let frac = Double(i) / Double(Self.nodeCount - 1)
                let px = origin.x + CGFloat(dx[r][i])
                let py = origin.y - CGFloat(spanH * frac)
                pts.append(CGPoint(x: px, y: py))
            }
            allPoints.append(pts)
        }

        return allPoints
    }
}

/// 「宋式焚香」26 节点可破风拨烟流体专注幕：
/// - 底部手绘宋式三足铜炉与按剩余时间比例真实燃短的檀香，香头炽红火星呼吸明灭并飘落金灰；
/// - 鼠标直接划过三缕水墨青烟时，指针风场实时劈开、卷曲、吹散烟柱，移开后重新聚拢。
public struct IncenseZenCurtainView: View {
    @ObservedObject public var focusSession: FocusSessionStore
    public let durationMinutes: Int
    public let boundTaskTitle: String?
    public let palette: OrchardPalette
    public var allowContinuousAnimation: Bool
    public let onCollapseCurtain: () -> Void
    public let onShrinkToPill: () -> Void
    public let onUnlockStop: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var smokeField = IncenseSmokeField()
    @ViewState private var hasSweptSmoke: Bool = false
    @ViewState private var confirmStop: Bool = false

    public init(
        focusSession: FocusSessionStore,
        durationMinutes: Int,
        boundTaskTitle: String?,
        palette: OrchardPalette,
        allowContinuousAnimation: Bool = true,
        onCollapseCurtain: @escaping () -> Void,
        onShrinkToPill: @escaping () -> Void,
        onUnlockStop: @escaping () -> Void
    ) {
        self.focusSession = focusSession
        self.durationMinutes = durationMinutes
        self.boundTaskTitle = boundTaskTitle
        self.palette = palette
        self.allowContinuousAnimation = allowContinuousAnimation
        self.onCollapseCurtain = onCollapseCurtain
        self.onShrinkToPill = onShrinkToPill
        self.onUnlockStop = onUnlockStop
    }

    private var remainingSeconds: Int {
        focusSession.remainingSeconds
    }

    private var burnRemainingRatio: Double {
        let total = Double(max(60, durationMinutes * 60))
        return min(1.0, max(0.04, Double(remainingSeconds) / total))
    }

    private var formattedCountdown: String {
        let m = remainingSeconds / 60
        let s = remainingSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    public var body: some View {
        ZStack {
            // 1. 六色东方文房器物沉静底幕（100% 不透明遮蔽底层文字透影，附纸/釉/漆专属肌理）
            RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous)
                .fill(palette.bg)
            OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: true, cornerRadius: OrchardRadius.l)
                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))

            // 2. 宋式铜炉 + 燃短檀香 + 26 节点可破风拨烟流体 Canvas（窗口被遮挡或低电量时自动暂停 36fps 步进）
            TimelineView(.animation(minimumInterval: 1.0 / 36.0, paused: reduceMotion || !allowContinuousAnimation)) { tl in
                let now = tl.date.timeIntervalSinceReferenceDate
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    let isCompactHeight = size.height < 430
                    let censerCenterX = size.width * 0.5
                    let censerBaseY = size.height - (isCompactHeight ? 42 : 54)
                    let stickBottomY = censerBaseY - 20
                    let maxStickHeight: CGFloat = min(isCompactHeight ? 66 : 105, size.height * (isCompactHeight ? 0.19 : 0.25))
                    let currentStickHeight = max(16, maxStickHeight * CGFloat(burnRemainingRatio))
                    let emberTip = CGPoint(x: censerCenterX, y: stickBottomY - currentStickHeight)

                    // A. 绘制三缕水墨青烟（紧凑态自倒计时与题款文字下方 126pt 起算，绝不与顶部文字撞叠）
                    let smokeTopY: CGFloat = isCompactHeight ? 126 : 80
                    let ribbons = smokeField.stepAndSample(now: reduceMotion ? 1.2 : now, origin: emberTip, topY: smokeTopY)
                    let widths: [CGFloat] = [2.4, 5.2, 3.4]
                    let baseAlphas: [Double] = palette.isDark ? [0.28, 0.16, 0.22] : [0.24, 0.13, 0.19]

                    for (rIdx, pts) in ribbons.enumerated() where pts.count >= 4 {
                        var smokePath = Path()
                        smokePath.move(to: pts[0])
                        for i in 1..<(pts.count - 1) {
                            let mid = CGPoint(
                                x: (pts[i].x + pts[i + 1].x) * 0.5,
                                y: (pts[i].y + pts[i + 1].y) * 0.5
                            )
                            smokePath.addQuadCurve(to: mid, control: pts[i])
                        }
                        if let last = pts.last {
                            smokePath.addLine(to: last)
                        }

                        let smokeColor = palette.inkSoft
                        ctx.stroke(
                            smokePath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    smokeColor.opacity(baseAlphas[rIdx] * 1.15),
                                    smokeColor.opacity(baseAlphas[rIdx]),
                                    smokeColor.opacity(0.01)
                                ]),
                                startPoint: emberTip,
                                endPoint: CGPoint(x: censerCenterX, y: smokeTopY)
                            ),
                            style: StrokeStyle(lineWidth: widths[rIdx], lineCap: .round, lineJoin: .round)
                        )
                    }

                    // B. 檀香木香柱（配朱砂细竹香脚）与呼吸炽红香头火星
                    var baseFoot = Path()
                    baseFoot.move(to: CGPoint(x: censerCenterX, y: stickBottomY + 2))
                    baseFoot.addLine(to: CGPoint(x: censerCenterX, y: stickBottomY - 6))
                    ctx.stroke(baseFoot, with: .color(palette.sealVermilion), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    var stick = Path()
                    stick.move(to: CGPoint(x: censerCenterX, y: stickBottomY - 5))
                    stick.addLine(to: emberTip)
                    ctx.stroke(
                        stick,
                        with: .color(Color(hex: "#8F6743")),
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                    )

                    // 香头白灰小帽
                    var ashTip = Path()
                    ashTip.move(to: emberTip)
                    ashTip.addLine(to: CGPoint(x: emberTip.x, y: emberTip.y - 3.2))
                    ctx.stroke(ashTip, with: .color(Color(hex: "#D5CEC2")), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

                    // 呼吸火星与暖金晕
                    let pulse = reduceMotion ? 0.75 : (0.62 + 0.38 * Foundation.sin(now * 3.1))
                    let glowR: CGFloat = 9.0 + CGFloat(pulse) * 4.5
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: emberTip.x - glowR, y: emberTip.y - glowR, width: glowR * 2, height: glowR * 2)),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(hex: "#FF6A3D").opacity(0.50 * pulse),
                                Color(hex: "#F6C85A").opacity(0.16 * pulse),
                                .clear
                            ]),
                            center: emberTip,
                            startRadius: 1,
                            endRadius: glowR
                        )
                    )
                    let coreR: CGFloat = 2.2
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: emberTip.x - coreR, y: emberTip.y - coreR, width: coreR * 2, height: coreR * 2)),
                        with: .color(Color(hex: "#FFB85C"))
                    )

                    // 偶飘香灰金尘
                    if !reduceMotion {
                        for a in 0..<2 {
                            let cycle = (now * 0.42 + Double(a) * 0.5).truncatingRemainder(dividingBy: 1.0)
                            let ay = emberTip.y + CGFloat(cycle) * (stickBottomY - emberTip.y + 6)
                            let ax = emberTip.x + CGFloat(Foundation.sin(cycle * 5.0 + Double(a) * 2.0)) * 7.0
                            let ashRect = CGRect(x: ax - 1.0, y: ay - 1.0, width: 2.0, height: 2.0)
                            ctx.fill(Path(ellipseIn: ashRect), with: .color(Color(hex: "#E5B869").opacity((1.0 - cycle) * 0.55)))
                        }
                    }

                    // C. 手绘宋式三足双耳铜炉
                    drawSongBronzeCenser(ctx: &ctx, centerX: censerCenterX, baseY: censerBaseY)
                }
            }
            .onContinuousHover { phase in
                guard !reduceMotion else { return }
                switch phase {
                case .active(let pt):
                    smokeField.updateCursor(pt)
                    if !hasSweptSmoke { hasSweptSmoke = true }
                case .ended:
                    smokeField.updateCursor(nil)
                }
            }

            // 3. 顶部倒计时题款与底部控制钮
            VStack(spacing: 6) {
                HStack {
                    OrchardButton(
                        "返回列表",
                        systemImage: "chevron.down",
                        variant: .secondaryPaper,
                        compact: true,
                        palette: palette
                    ) {
                        onCollapseCurtain()
                    }

                    Spacer()

                    OrchardButton(
                        "迷你小窗",
                        systemImage: "pip.enter",
                        variant: .subtleTint,
                        compact: true,
                        palette: palette
                    ) {
                        HapticsEngine.snap()
                        onShrinkToPill()
                    }
                    .help("缩小为桌面迷你专注计时条")
                }

                VStack(spacing: 3) {
                    Text(formattedCountdown)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())

                    if let title = boundTaskTitle, !title.isEmpty {
                        Text("正在专注 · \(title)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .lineLimit(1)
                    } else {
                        Text("安心专注 · 做好眼前这一件事")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                    }

                    Text(hasSweptSmoke ? "安心专注 · 不急不躁" : "已完成 \(Int((1.0 - burnRemainingRatio) * 100))% · 鼠标轻划可拨动烟雾")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
                .padding(.top, 2)

                Spacer()

                HStack {
                    Spacer()
                    OrchardButton(
                        confirmStop ? "再点结束本次专注" : "结束专注",
                        systemImage: confirmStop ? "stop.fill" : nil,
                        variant: confirmStop ? .dangerConfirm : .secondaryPaper,
                        compact: true,
                        palette: palette
                    ) {
                        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                        if !confirmStop {
                            confirmStop = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmStop = false
                            }
                        } else {
                            confirmStop = false
                            HapticsEngine.snap()
                            onUnlockStop()
                        }
                    }
                    Spacer()
                }
            }
            .padding(14)
        }
        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1)
        )
    }

    private func drawSongBronzeCenser(ctx: inout GraphicsContext, centerX: CGFloat, baseY: CGFloat) {
        let bronzeLight = palette.isDark ? Color(hex: "#B5955F") : Color(hex: "#9F7E49")
        let bronzeDeep = palette.isDark ? Color(hex: "#5A472B") : Color(hex: "#5E492B")
        let rimGold = Color(hex: "#DFC084")

        // 案面三足落地暗影
        let shadowRect = CGRect(x: centerX - 24, y: baseY + 6.5, width: 48, height: 6)
        ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(palette.isDark ? 0.36 : 0.14)))

        // 三足
        for legOffset: CGFloat in [-16, 0, 16] {
            var leg = Path()
            leg.move(to: CGPoint(x: centerX + legOffset * 0.82, y: baseY - 4))
            leg.addLine(to: CGPoint(x: centerX + legOffset, y: baseY + 9))
            ctx.stroke(leg, with: .color(bronzeDeep), style: StrokeStyle(lineWidth: legOffset == 0 ? 3.2 : 3.6, lineCap: .round))
        }

        // 双耳
        for sign: CGFloat in [-1, 1] {
            var ear = Path()
            ear.move(to: CGPoint(x: centerX + sign * 25, y: baseY - 19))
            ear.addQuadCurve(
                to: CGPoint(x: centerX + sign * 22, y: baseY - 9),
                control: CGPoint(x: centerX + sign * 35, y: baseY - 16)
            )
            ctx.stroke(ear, with: .color(bronzeLight), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }

        // 炉腹
        let bowlRect = CGRect(x: centerX - 26, y: baseY - 22, width: 52, height: 19)
        var bowl = Path()
        bowl.move(to: CGPoint(x: bowlRect.minX, y: bowlRect.minY))
        bowl.addQuadCurve(
            to: CGPoint(x: centerX, y: bowlRect.maxY),
            control: CGPoint(x: bowlRect.minX + 3, y: bowlRect.maxY)
        )
        bowl.addQuadCurve(
            to: CGPoint(x: bowlRect.maxX, y: bowlRect.minY),
            control: CGPoint(x: bowlRect.maxX - 3, y: bowlRect.maxY)
        )
        bowl.closeSubpath()

        ctx.fill(
            bowl,
            with: .linearGradient(
                Gradient(colors: [bronzeLight, bronzeDeep]),
                startPoint: CGPoint(x: centerX, y: bowlRect.minY),
                endPoint: CGPoint(x: centerX, y: bowlRect.maxY)
            )
        )
        ctx.stroke(bowl, with: .color(rimGold.opacity(0.65)), lineWidth: 1.0)

        // 宋炉腰部弦纹浮雕线
        var waist = Path()
        waist.move(to: CGPoint(x: centerX - 22, y: baseY - 14))
        waist.addQuadCurve(to: CGPoint(x: centerX + 22, y: baseY - 14), control: CGPoint(x: centerX, y: baseY - 12))
        ctx.stroke(waist, with: .color(rimGold.opacity(0.45)), lineWidth: 0.85)

        // 炉口香灰面与随进度积落的微香灰
        let mouthRect = CGRect(x: centerX - 27, y: baseY - 24.5, width: 54, height: 5.5)
        ctx.fill(Path(ellipseIn: mouthRect), with: .color(Color(hex: "#CFC7B8")))
        let burnedSpecs = Int((1.0 - burnRemainingRatio) * 8.0)
        for idx in 0..<burnedSpecs {
            let offsetX = CGFloat((idx % 2 == 0 ? 1 : -1) * (3 + idx * 2))
            let specRect = CGRect(x: centerX + offsetX - 1.5, y: baseY - 22.8, width: 3.0, height: 1.3)
            ctx.fill(Path(ellipseIn: specRect), with: .color(Color(hex: "#8E8578").opacity(0.75)))
        }
        ctx.stroke(Path(ellipseIn: mouthRect), with: .color(rimGold), lineWidth: 1.2)
    }
}

// MARK: - Stage 3 (`186 × 38`) 迷你燃香灵动浮囊

/// 第四窗口形态 `CardStage.focusPill`（`186 × 38 pt`）：
/// 桌面迷你灵动岛流光专注胶囊，左起平滑翠绿进度流光与等宽倒计时，悬停浮现一键展开按钮。
public struct FocusIncensePillStageView: View {
    @ObservedObject public var focusSession: FocusSessionStore
    public let durationMinutes: Int
    public let boundTaskTitle: String?
    public let palette: OrchardPalette
    public let themeStyle: WorkspaceCoordinator.ThemeStyle
    public let paperOpacity: Double
    public let onExpandBack: () -> Void
    public let onStopFocus: () -> Void
    public var onHideDesktop: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false

    public init(
        focusSession: FocusSessionStore,
        durationMinutes: Int,
        boundTaskTitle: String?,
        palette: OrchardPalette,
        themeStyle: WorkspaceCoordinator.ThemeStyle,
        paperOpacity: Double,
        onExpandBack: @escaping () -> Void,
        onStopFocus: @escaping () -> Void,
        onHideDesktop: (() -> Void)? = nil
    ) {
        self.focusSession = focusSession
        self.durationMinutes = durationMinutes
        self.boundTaskTitle = boundTaskTitle
        self.palette = palette
        self.themeStyle = themeStyle
        self.paperOpacity = paperOpacity
        self.onExpandBack = onExpandBack
        self.onStopFocus = onStopFocus
        self.onHideDesktop = onHideDesktop
    }

    private var remainingSeconds: Int {
        focusSession.remainingSeconds
    }

    private var elapsedRatio: CGFloat {
        let total = CGFloat(max(60, durationMinutes * 60))
        let elapsed = total - CGFloat(max(0, remainingSeconds))
        return min(1.0, max(0.06, elapsed / total))
    }

    private var countdownText: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }

    private var pillGlowGradient: LinearGradient {
        let sAlpha = palette.isDark ? 0.34 : 0.20
        let mAlpha = palette.isDark ? 0.42 : 0.24
        let eAlpha = palette.isDark ? 0.18 : 0.10
        if elapsedRatio >= 0.995 {
            return LinearGradient(
                stops: [
                    .init(color: palette.islandGlowStart.opacity(sAlpha + 0.06), location: 0.0),
                    .init(color: palette.islandGlowEnd.opacity(mAlpha + 0.06), location: 0.55),
                    .init(color: palette.islandGlowEnd.opacity(mAlpha + 0.08), location: 0.98),
                    .init(color: palette.islandGlowEnd.opacity(mAlpha + 0.08), location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        let r = min(max(elapsedRatio, 0.04), 0.97)
        let mid = max(0.01, r * 0.80)
        let fadeEnd = min(1.0, r + 0.18)
        return LinearGradient(
            stops: [
                .init(color: palette.islandGlowStart.opacity(sAlpha), location: 0.0),
                .init(color: palette.islandGlowEnd.opacity(mAlpha), location: mid),
                .init(color: palette.islandGlowEnd.opacity(eAlpha), location: r),
                .init(color: .clear, location: fadeEnd)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    public var body: some View {
        ZStack {
            Capsule(style: .circular)
                .fill(palette.islandBg.opacity(max(0.76, paperOpacity)))

            Capsule(style: .circular)
                .fill(pillGlowGradient)

            HStack(spacing: 6) {
                Circle()
                    .fill(palette.isDark ? palette.islandGlowEnd : palette.islandGlowStart)
                    .frame(width: 6.5, height: 6.5)

                Text(boundTaskTitle?.isEmpty == false ? boundTaskTitle! : "专注中")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.islandInk)
                    .lineLimit(1)

                Spacer(minLength: 4)

                // 悬停时原位将倒计时平滑切换为「展开」胶囊，零水平文字挤压跳变
                ZStack(alignment: .trailing) {
                    Text(countdownText)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.isDark ? palette.islandGlowEnd : palette.islandGlowStart)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .opacity(isHovered ? 0.0 : 1.0)

                    Button {
                        HapticsEngine.snap()
                        onExpandBack()
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("展开")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(palette.onBrand)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(palette.brand, in: Capsule())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .opacity(isHovered ? 1.0 : 0.0)
                    .allowsHitTesting(isHovered)
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(width: 186, height: 38)
        .overlay(
            Capsule()
                .strokeBorder(isHovered ? palette.brand.opacity(0.65) : palette.islandRim, lineWidth: 1)
        )
        .onHover { h in
            withAnimation(.easeInOut(duration: 0.16)) {
                isHovered = h
            }
        }
        .onTapGesture(count: 2) {
            HapticsEngine.snap()
            onExpandBack()
        }
        .orchardContextPopover(palette: palette) { dismiss in
            VStack(alignment: .leading, spacing: 3) {
                OrchardMenuRow("展开主面板", systemImage: "arrow.up.left.and.arrow.down.right", palette: palette) {
                    dismiss()
                    onExpandBack()
                }
                if let hide = onHideDesktop {
                    OrchardMenuRow("隐藏到顶部菜单栏", systemImage: "menubar.rectangle", palette: palette) {
                        dismiss()
                        hide()
                    }
                }
                OrchardHairline(palette: palette)
                OrchardMenuRow("结束本次专注", systemImage: "stop.circle", isDestructiveTwoStep: true, palette: palette) {
                    dismiss()
                    onStopFocus()
                }
            }
            .padding(7)
            .frame(width: 176)
        }
        .help("双击或点击「展开」回到主面板（右键打开专注快捷菜单）")
    }
}
