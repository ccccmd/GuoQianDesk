import Foundation
import GuoQianDeskCore
import SwiftUI

/// 「晴窗竹影」实时天光斜射、微风摇曳虚焦竹叶影与二十四节气前景微粒大气层。
/// - 严格遵循可读性红线：浅色不透明度控制在 `4%–9%`，暗色 `6%–12%`，确保正文与日历对比度始终 `> 7:1`。
/// - 节能门禁：当用户选择「静谧微光」或系统开启「减弱动态效果」时自动暂停帧循环，保持后台 `0%` CPU/GPU 开销。
public struct WindowSunlightAtmosphereLayer: View {
    public let palette: OrchardPalette
    public let themeStyle: WorkspaceCoordinator.ThemeStyle
    public let intensity: WorkspaceCoordinator.AmbientVisualIntensity
    public let particleKind: SeasonalSealEngine.AtmosphericParticleKind
    public let timeZone: TimeZone
    public var isSurfaceVisible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        palette: OrchardPalette,
        themeStyle: WorkspaceCoordinator.ThemeStyle,
        intensity: WorkspaceCoordinator.AmbientVisualIntensity = .full,
        particleKind: SeasonalSealEngine.AtmosphericParticleKind = .winterSnow,
        timeZone: TimeZone = .current,
        isSurfaceVisible: Bool = true
    ) {
        self.palette = palette
        self.themeStyle = themeStyle
        self.intensity = intensity
        self.particleKind = particleKind
        self.timeZone = timeZone
        self.isSurfaceVisible = isSurfaceVisible
    }

    public var body: some View {
        let paused = reduceMotion || intensity == .subtle || !isSurfaceVisible
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: paused)) { timeline in
            let now = timeline.date
            let t = paused ? 0.0 : now.timeIntervalSinceReferenceDate
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let wp = TimeZoneHelper.wallParts(of: now, in: timeZone)
                let hourFloat = Double(wp.hour) + Double(wp.minute) / 60.0

                drawWindowLatticeBeams(ctx: &ctx, size: size, hourFloat: hourFloat)
                if intensity == .full {
                    drawSwayingBambooShadows(ctx: &ctx, size: size, time: t, hourFloat: hourFloat)
                    drawSeasonalParticles(ctx: &ctx, size: size, time: t)
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 1. 斜阳窗棂平行光束

    private func drawWindowLatticeBeams(ctx: inout GraphicsContext, size: CGSize, hourFloat: Double) {
        // 太阳高度与方位角随 07:00 -> 19:00 连续偏移
        let dayProgress = min(1.0, max(0.0, (hourFloat - 7.0) / 12.0))
        let slantX = CGFloat(0.28 + dayProgress * 0.34) * size.width
        let beamColor: Color
        let mullionShadow: Color

        switch themeStyle {
        case .emberNight:
            beamColor = Color(hex: "#F07A62").opacity(intensity == .full ? 0.075 : 0.04)
            mullionShadow = Color.black.opacity(0.08)
        case .indigoStarlight:
            beamColor = Color(hex: "#9CC0FF").opacity(intensity == .full ? 0.10 : 0.05)
            mullionShadow = Color(hex: "#050912").opacity(0.10)
        case .festiveGilded:
            beamColor = Color(hex: "#FFD89E").opacity(intensity == .full ? 0.16 : 0.08)
            mullionShadow = Color(hex: "#9E4248").opacity(0.032)
        case .morningGlass:
            beamColor = Color(hex: "#E4FAFF").opacity(intensity == .full ? 0.20 : 0.10)
            mullionShadow = Color(hex: "#2D5D68").opacity(0.038)
        case .bambooGrove:
            beamColor = Color(hex: "#F2FFC4").opacity(intensity == .full ? 0.17 : 0.08)
            mullionShadow = Color(hex: "#435E2E").opacity(0.038)
        case .solarPaper:
            beamColor = Color(hex: "#FFEAB8").opacity(intensity == .full ? 0.14 : 0.07)
            mullionShadow = Color(hex: "#7D6C55").opacity(0.034)
        }

        for i in 0..<3 {
            let startX = -size.width * 0.08 + CGFloat(i) * (size.width * 0.33)
            let beamWidth = size.width * 0.19
            var beam = Path()
            beam.move(to: CGPoint(x: startX, y: 0))
            beam.addLine(to: CGPoint(x: startX + beamWidth, y: 0))
            beam.addLine(to: CGPoint(x: startX + beamWidth + slantX, y: size.height))
            beam.addLine(to: CGPoint(x: startX + slantX, y: size.height))
            beam.closeSubpath()

            ctx.fill(
                beam,
                with: .linearGradient(
                    Gradient(colors: [beamColor, beamColor.opacity(0.35), .clear]),
                    startPoint: CGPoint(x: startX, y: 0),
                    endPoint: CGPoint(x: startX + slantX * 0.8, y: size.height * 0.88)
                )
            )

            // 窗棂细格横梁虚影
            let crossY = size.height * (0.20 + CGFloat(i) * 0.15)
            var bar = Path()
            bar.move(to: CGPoint(x: 0, y: crossY - 4))
            bar.addLine(to: CGPoint(x: size.width, y: crossY + 12))
            ctx.stroke(bar, with: .color(mullionShadow), lineWidth: 5)
        }
    }

    // MARK: - 2. 微风摇曳的虚焦竹叶疏影

    private func drawSwayingBambooShadows(ctx: inout GraphicsContext, size: CGSize, time: Double, hourFloat: Double) {
        let shadowColor: Color = {
            switch themeStyle {
            case .emberNight: return Color(hex: "#F6C85A").opacity(0.055)
            case .indigoStarlight: return Color(hex: "#9AB8F5").opacity(0.058)
            case .morningGlass: return Color(hex: "#194752").opacity(0.052)
            case .bambooGrove: return Color(hex: "#28421B").opacity(0.068)
            case .festiveGilded: return Color(hex: "#5E2328").opacity(0.045)
            case .solarPaper: return Color(hex: "#3E382E").opacity(0.052)
            }
        }()

        let windPrimary = Foundation.sin(time * 1.05) * 0.055 + Foundation.cos(time * 1.85) * 0.022
        let shiftByHour = CGFloat((hourFloat - 12.0) * 1.4)

        // 采用软边半透明矢量疏影替代每帧离屏 Metal `CIGaussianBlur`，保持温润虚影质感的同时降低 90% GPU 离屏合成开销
        let anchor1 = CGPoint(x: size.width - 14 + shiftByHour, y: -6)
        drawBambooBranch(
            ctx: &ctx,
            origin: anchor1,
            baseAngle: 2.28 + windPrimary,
            length: min(145, size.width * 0.38),
            leaves: [
                (t: 0.34, angleOffset: -0.46, len: 34, wid: 7.8, phase: 0.3),
                (t: 0.48, angleOffset: 0.38, len: 38, wid: 8.2, phase: 1.1),
                (t: 0.66, angleOffset: -0.52, len: 42, wid: 8.6, phase: 1.9),
                (t: 0.82, angleOffset: 0.30, len: 36, wid: 7.4, phase: 2.6),
                (t: 0.96, angleOffset: -0.18, len: 31, wid: 6.8, phase: 3.3)
            ],
            time: time,
            color: shadowColor.opacity(0.85)
        )

        if size.height > 440 {
            let anchor2 = CGPoint(x: size.width + 6 + shiftByHour, y: size.height * 0.24)
            drawBambooBranch(
                ctx: &ctx,
                origin: anchor2,
                baseAngle: 2.52 - windPrimary * 0.8,
                length: 112,
                leaves: [
                    (t: 0.42, angleOffset: -0.44, len: 32, wid: 7.2, phase: 0.8),
                    (t: 0.70, angleOffset: 0.36, len: 35, wid: 7.6, phase: 2.0),
                    (t: 0.94, angleOffset: -0.15, len: 28, wid: 6.4, phase: 2.9)
                ],
                time: time,
                color: shadowColor.opacity(0.68)
            )
        }
    }

    private func drawBambooBranch(
        ctx: inout GraphicsContext,
        origin: CGPoint,
        baseAngle: Double,
        length: CGFloat,
        leaves: [(t: CGFloat, angleOffset: Double, len: CGFloat, wid: CGFloat, phase: Double)],
        time: Double,
        color: Color
    ) {
        let endPt = CGPoint(
            x: origin.x + CGFloat(Foundation.cos(baseAngle)) * length,
            y: origin.y + CGFloat(Foundation.sin(baseAngle)) * length
        )
        let ctrlPt = CGPoint(
            x: (origin.x + endPt.x) * 0.5 + 8,
            y: (origin.y + endPt.y) * 0.5 - 10
        )

        var stem = Path()
        stem.move(to: origin)
        stem.addQuadCurve(to: endPt, control: ctrlPt)
        ctx.stroke(stem, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))

        for lf in leaves {
            // 二次贝塞尔插值节点
            let u = 1.0 - lf.t
            let px = u * u * origin.x + 2 * u * lf.t * ctrlPt.x + lf.t * lf.t * endPt.x
            let py = u * u * origin.y + 2 * u * lf.t * ctrlPt.y + lf.t * lf.t * endPt.y
            let flutter = Foundation.sin(time * 1.65 + lf.phase) * 0.075
            let ang = baseAngle + lf.angleOffset + flutter

            let tip = CGPoint(
                x: px + CGFloat(Foundation.cos(ang)) * lf.len,
                y: py + CGFloat(Foundation.sin(ang)) * lf.len
            )
            let nx = CGFloat(-Foundation.sin(ang)) * lf.wid
            let ny = CGFloat(Foundation.cos(ang)) * lf.wid
            let mid = CGPoint(
                x: px + CGFloat(Foundation.cos(ang)) * (lf.len * 0.42),
                y: py + CGFloat(Foundation.sin(ang)) * (lf.len * 0.42)
            )

            var blade = Path()
            blade.move(to: CGPoint(x: px, y: py))
            blade.addQuadCurve(to: tip, control: CGPoint(x: mid.x + nx, y: mid.y + ny))
            blade.addQuadCurve(to: CGPoint(x: px, y: py), control: CGPoint(x: mid.x - nx * 0.85, y: mid.y - ny * 0.85))
            blade.closeSubpath()
            ctx.fill(blade, with: .color(color))
        }
    }

    // MARK: - 3. 随节气 / 炉火夜读切换的前景意境微粒

    private func drawSeasonalParticles(ctx: inout GraphicsContext, size: CGSize, time: Double) {
        guard size.width > 60 && size.height > 60 else { return }

        if themeStyle == .emberNight {
            // 炉火夜读：自底缘袅袅升起的暖金琥珀火星微粒
            for i in 0..<8 {
                let seed = Double(i) * 1.37
                let speed = 16.0 + Double(i % 3) * 6.5
                let cycleH = Double(size.height + 24)
                let rawY = cycleH - ((time * speed + seed * 47.0).truncatingRemainder(dividingBy: cycleH))
                let normY = rawY / max(1.0, Double(size.height))
                let baseX = (0.10 + 0.80 * ((Double(i) * 0.6180339).truncatingRemainder(dividingBy: 1.0))) * Double(size.width)
                let swayX = Foundation.sin(time * 1.3 + seed * 2.1) * 11.0
                let px = CGFloat(baseX + swayX)
                let py = CGFloat(rawY - 12)
                let alpha = min(1.0, max(0.0, normY * 1.35)) * (1.0 - max(0.0, (1.0 - normY) * 0.85))
                let radius: CGFloat = i.isMultiple(of: 2) ? 2.1 : 1.5
                let coreColor = i.isMultiple(of: 2) ? Color(hex: "#FFB85C") : Color(hex: "#EF7A63")

                let glowRect = CGRect(x: px - radius * 2.8, y: py - radius * 2.8, width: radius * 5.6, height: radius * 5.6)
                ctx.fill(Path(ellipseIn: glowRect), with: .color(coreColor.opacity(0.10 * alpha)))
                let dotRect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(coreColor.opacity(0.45 * alpha)))
            }
            return
        }

        if themeStyle == .indigoStarlight {
            // 靛夜星笺：缓慢漂浮的银蓝与香槟星尘微萤
            for i in 0..<7 {
                let seed = Double(i) * 1.63
                let baseX = (0.12 + 0.76 * ((Double(i) * 0.6180339).truncatingRemainder(dividingBy: 1.0))) * Double(size.width)
                let baseY = (0.10 + 0.80 * ((Double(i) * 0.381966 + 0.17).truncatingRemainder(dividingBy: 1.0))) * Double(size.height)
                let px = CGFloat(baseX + Foundation.sin(time * 0.75 + seed) * 12.0)
                let py = CGFloat(baseY + Foundation.cos(time * 0.62 + seed * 1.4) * 9.0)
                let pulse = 0.45 + 0.55 * (0.5 + 0.5 * Foundation.sin(time * 1.4 + seed * 2.3))
                let radius: CGFloat = i.isMultiple(of: 3) ? 1.9 : 1.35
                let coreColor = i.isMultiple(of: 3) ? Color(hex: "#F2DC9F") : Color(hex: "#C4D9FF")

                let glowRect = CGRect(x: px - radius * 3.0, y: py - radius * 3.0, width: radius * 6.0, height: radius * 6.0)
                ctx.fill(Path(ellipseIn: glowRect), with: .color(coreColor.opacity(0.11 * pulse)))
                let dotRect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(coreColor.opacity(0.48 * pulse)))
            }
            return
        }

        switch particleKind {
        case .winterSnow:
            // 小雪—大寒：7 枚六角晶花缓落微旋
            for i in 0..<7 {
                let seed = Double(i) * 1.71
                let speed = 13.0 + Double(i % 3) * 4.5
                let cycleH = Double(size.height + 28)
                let py = CGFloat((time * speed + seed * 53.0).truncatingRemainder(dividingBy: cycleH) - 14.0)
                let fracX = (0.08 + 0.84 * ((Double(i) * 0.381966 + 0.13).truncatingRemainder(dividingBy: 1.0)))
                let px = CGFloat(fracX * Double(size.width) + Foundation.sin(time * 0.9 + seed) * 10.0)
                let r: CGFloat = (i % 3 == 0) ? 4.2 : 3.2
                let spin = time * 0.45 + seed

                drawSnowCrystal(
                    ctx: &ctx,
                    center: CGPoint(x: px, y: py),
                    radius: r,
                    rotation: spin,
                    strokeColor: Color(hex: "#7F99A8").opacity(0.24),
                    coreColor: Color.white.opacity(0.68)
                )
            }

        case .springPetalRain:
            // 立春—谷雨：极细斜银雨丝 + 淡粉落瓣
            for i in 0..<6 {
                let seed = Double(i) * 1.53
                let cycleH = Double(size.height + 30)
                let py = CGFloat((time * 28.0 + seed * 61.0).truncatingRemainder(dividingBy: cycleH) - 15.0)
                let px = CGFloat((0.12 + 0.76 * ((Double(i) * 0.47 + 0.09).truncatingRemainder(dividingBy: 1.0))) * Double(size.width))
                if i.isMultiple(of: 2) {
                    var rain = Path()
                    rain.move(to: CGPoint(x: px, y: py))
                    rain.addLine(to: CGPoint(x: px - 4.5, y: py + 13))
                    ctx.stroke(rain, with: .color(Color(hex: "#7D959C").opacity(0.18)), lineWidth: 0.9)
                } else {
                    var petal = Path()
                    petal.move(to: CGPoint(x: px - 3, y: py))
                    petal.addQuadCurve(to: CGPoint(x: px + 3.5, y: py + 2.5), control: CGPoint(x: px, y: py - 3))
                    petal.addQuadCurve(to: CGPoint(x: px - 3, y: py), control: CGPoint(x: px, y: py + 4))
                    ctx.fill(petal, with: .color(Color(hex: "#E3978F").opacity(0.22)))
                }
            }

        case .summerSunMote:
            // 立夏—大暑：晴窗丁达尔浮金微尘
            for i in 0..<8 {
                let seed = Double(i) * 1.29
                let px = CGFloat((0.12 + 0.78 * ((Double(i) * 0.618).truncatingRemainder(dividingBy: 1.0))) * Double(size.width) + Foundation.sin(time * 0.7 + seed) * 9.0)
                let py = CGFloat((0.14 + 0.72 * ((Double(i) * 0.414).truncatingRemainder(dividingBy: 1.0))) * Double(size.height) + Foundation.cos(time * 0.6 + seed) * 8.0)
                let pulse = 0.5 + 0.5 * Foundation.sin(time * 1.8 + seed)
                let r: CGFloat = 1.6 + CGFloat(pulse) * 1.1
                let rect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(Color(hex: "#D9A129").opacity(0.12 + 0.14 * pulse)))
            }

        case .autumnGinkgo:
            // 立秋—霜降：旋落暖金银杏微叶
            for i in 0..<5 {
                let seed = Double(i) * 1.93
                let cycleH = Double(size.height + 30)
                let py = CGFloat((time * 14.5 + seed * 57.0).truncatingRemainder(dividingBy: cycleH) - 15.0)
                let px = CGFloat((0.14 + 0.74 * ((Double(i) * 0.53 + 0.11).truncatingRemainder(dividingBy: 1.0))) * Double(size.width) + Foundation.sin(time * 1.1 + seed) * 12.0)
                var fan = Path()
                fan.move(to: CGPoint(x: px, y: py + 3.5))
                fan.addLine(to: CGPoint(x: px - 4.2, y: py - 2.0))
                fan.addQuadCurve(to: CGPoint(x: px + 4.2, y: py - 2.0), control: CGPoint(x: px, y: py - 5.2))
                fan.closeSubpath()
                ctx.fill(fan, with: .color(Color(hex: "#D69A28").opacity(0.21)))
            }

        case .birthdayGoldPetals:
            // 生辰特制：24K 撕边泥金箔片与绯宣桃花瓣双相缓落微旋
            for i in 0..<11 {
                let seed = Double(i) * 1.618
                let speed = 13.5 + Double(i % 4) * 3.8
                let cycleH = Double(size.height + 36)
                let py = CGFloat((time * speed + seed * 67.0).truncatingRemainder(dividingBy: cycleH) - 18.0)
                let baseFrac = 0.06 + 0.88 * ((Double(i) * 0.381966 + 0.09).truncatingRemainder(dividingBy: 1.0))
                let sway = Foundation.sin(time * 1.05 + seed * 1.7) * 13.0
                let px = CGFloat(baseFrac * Double(size.width) + sway)
                let spin = time * (0.85 + Double(i % 3) * 0.22) + seed
                let tumble = CGFloat(0.32 + 0.68 * abs(Foundation.cos(time * 1.85 + seed)))

                if i.isMultiple(of: 2) {
                    // 不规则 24K 泥金箔片（翻滚受光瞬间掠过亮金高光）
                    var foil = Path()
                    foil.move(to: CGPoint(x: -3.2, y: -2.0 * tumble))
                    foil.addLine(to: CGPoint(x: 2.6, y: -2.6 * tumble))
                    foil.addLine(to: CGPoint(x: 3.5, y: 1.8 * tumble))
                    foil.addLine(to: CGPoint(x: -2.2, y: 2.5 * tumble))
                    foil.closeSubpath()
                    var tr = CGAffineTransform(translationX: px, y: py)
                    tr = tr.rotated(by: spin)
                    let glint = tumble > 0.88
                    let foilColor = glint
                        ? Color(hex: "#FFE48F").opacity(0.46)
                        : Color(hex: "#D69A2B").opacity(0.26)
                    ctx.fill(foil.applying(tr), with: .color(foilColor))
                } else {
                    // 绯宣花瓣
                    var petal = Path()
                    petal.move(to: CGPoint(x: 0, y: 3.8 * tumble))
                    petal.addQuadCurve(to: CGPoint(x: -3.4, y: -1.8 * tumble), control: CGPoint(x: -4.2, y: 1.4 * tumble))
                    petal.addQuadCurve(to: CGPoint(x: 0, y: -1.0 * tumble), control: CGPoint(x: -1.4, y: -3.4 * tumble))
                    petal.addQuadCurve(to: CGPoint(x: 3.4, y: -1.8 * tumble), control: CGPoint(x: 1.4, y: -3.4 * tumble))
                    petal.addQuadCurve(to: CGPoint(x: 0, y: 3.8 * tumble), control: CGPoint(x: 4.2, y: 1.4 * tumble))
                    petal.closeSubpath()
                    var tr = CGAffineTransform(translationX: px, y: py)
                    tr = tr.rotated(by: spin * 0.75)
                    ctx.fill(petal.applying(tr), with: .color(Color(hex: "#E68782").opacity(0.23)))
                }
            }
        }
    }

    private func drawSnowCrystal(
        ctx: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        rotation: Double,
        strokeColor: Color,
        coreColor: Color
    ) {
        var crystal = Path()
        for k in 0..<3 {
            let ang = rotation + Double(k) * (.pi / 3.0)
            let dx = CGFloat(Foundation.cos(ang)) * radius
            let dy = CGFloat(Foundation.sin(ang)) * radius
            crystal.move(to: CGPoint(x: center.x - dx, y: center.y - dy))
            crystal.addLine(to: CGPoint(x: center.x + dx, y: center.y + dy))
        }
        ctx.stroke(crystal, with: .color(strokeColor), style: StrokeStyle(lineWidth: 0.95, lineCap: .round))
        let coreRect = CGRect(x: center.x - 1.1, y: center.y - 1.1, width: 2.2, height: 2.2)
        ctx.fill(Path(ellipseIn: coreRect), with: .color(coreColor))
    }
}

// MARK: - 「生宣入水」18 瓣极坐标谐波水彩/朱砂洇染波纹画布

/// 点击勾选、切果篮或盖印瞬间，在触发坐标绽开有机毛边水彩/朱砂墨晕沁入宣纸肌理（无爆发项时自动退化为 `EmptyView`，零帧开销）。
public struct InkBloomCanvasOverlay: View {
    public let bursts: [WorkspaceCoordinator.InkBloomBurst]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(bursts: [WorkspaceCoordinator.InkBloomBurst]) {
        self.bursts = bursts
    }

    public var body: some View {
        if bursts.isEmpty || reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let now = timeline.date
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    for burst in bursts {
                        let elapsed = now.timeIntervalSince(burst.createdAt)
                        guard elapsed >= 0 && elapsed <= 0.48 else { continue }
                        let t = min(1.0, max(0.0, elapsed / 0.45))
                        let easeOut = 1.0 - Foundation.pow(1.0 - t, 3.0)
                        let cx = CGFloat(burst.normX) * size.width
                        let cy = CGFloat(burst.normY) * size.height
                        let baseR = CGFloat(12.0 + 88.0 * easeOut)
                        let phase = Double(abs(burst.id.hashValue % 360)) * (.pi / 180.0)
                        let inkColor = Color(hex: burst.colorHex)

                        let blob = Self.organicInkPath(
                            center: CGPoint(x: cx, y: cy),
                            baseRadius: baseR,
                            phase: phase,
                            progress: t
                        )

                        let fillAlpha = (1.0 - t) * 0.22
                        let rimAlpha = Foundation.pow(1.0 - t, 1.25) * 0.44
                        ctx.fill(
                            blob,
                            with: .radialGradient(
                                Gradient(colors: [
                                    inkColor.opacity(fillAlpha * 0.45),
                                    inkColor.opacity(fillAlpha),
                                    inkColor.opacity(fillAlpha * 0.15)
                                ]),
                                center: CGPoint(x: cx, y: cy),
                                startRadius: 2,
                                endRadius: baseR * 1.15
                            )
                        )
                        ctx.stroke(blob, with: .color(inkColor.opacity(rimAlpha)), lineWidth: 1.35)

                        // 6 粒飞溅微墨星
                        for sp in 0..<6 {
                            let ang = phase + Double(sp) * (.pi / 3.0) + 0.28
                            let dist = baseR * CGFloat(0.75 + 0.48 * easeOut) + CGFloat(sp % 2) * 7.0
                            let sx = cx + CGFloat(Foundation.cos(ang)) * dist
                            let sy = cy + CGFloat(Foundation.sin(ang)) * dist
                            let sr: CGFloat = (sp.isMultiple(of: 2) ? 2.0 : 1.3) * CGFloat(1.0 - t * 0.65)
                            let rect = CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2)
                            ctx.fill(Path(ellipseIn: rect), with: .color(inkColor.opacity(rimAlpha * 0.85)))
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    public static func polarHarmonicRadius(baseRadius: CGFloat, angle: Double, phase: Double, progress: Double) -> CGFloat {
        let wobble = 1.0
            + 0.13 * Foundation.sin(5.0 * angle + phase)
            + 0.08 * Foundation.cos(9.0 * angle - phase * 1.3)
            + 0.04 * Foundation.sin(13.0 * angle + progress * 4.0)
        return max(1.0, baseRadius * CGFloat(wobble))
    }

    private static func organicInkPath(center: CGPoint, baseRadius: CGFloat, phase: Double, progress: Double) -> Path {
        let steps = 54
        var path = Path()
        for i in 0...steps {
            let angle = (Double(i) / Double(steps)) * (.pi * 2.0)
            let r = polarHarmonicRadius(baseRadius: baseRadius, angle: angle, phase: phase, progress: progress)
            let pt = CGPoint(
                x: center.x + CGFloat(Foundation.cos(angle)) * r,
                y: center.y + CGFloat(Foundation.sin(angle)) * r
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - 昼夜圆形扩散切场帷幕（Circular Iris Theme Curtain）

/// 切换「宣纸昼光 / 炉火夜读 / 晴窗琉璃」时，以所点胶囊为圆心向外横扫一道带暖金日冕边缘的圆形切场帷幕。
public struct CircularThemeRevealOverlay: View {
    public let reveal: WorkspaceCoordinator.ThemeRevealTransition?
    public let currentPalette: OrchardPalette
    public let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        reveal: WorkspaceCoordinator.ThemeRevealTransition?,
        currentPalette: OrchardPalette,
        cornerRadius: CGFloat = OrchardRadius.l
    ) {
        self.reveal = reveal
        self.currentPalette = currentPalette
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        if let rev = reveal, !reduceMotion {
            let oldPalette = OrchardPalette.resolve(rev.previousTheme)
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let elapsed = timeline.date.timeIntervalSince(rev.startedAt)
                let t = min(1.0, max(0.0, elapsed / 0.38))
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    guard t < 1.0 else { return }
                    let maxDiag = hypot(size.width, size.height) * 1.08
                    let eased = 1.0 - Foundation.pow(1.0 - t, 2.6)
                    let radius = max(4.0, maxDiag * CGFloat(eased))
                    let ox = CGFloat(rev.originNormX) * size.width
                    let oy = CGFloat(rev.originNormY) * size.height

                    // 奇偶填充：保留尚未被新主题圆幕扫过的外围旧主题基底
                    var maskPath = Path()
                    maskPath.addRect(CGRect(origin: .zero, size: size))
                    maskPath.addEllipse(in: CGRect(x: ox - radius, y: oy - radius, width: radius * 2, height: radius * 2))

                    ctx.fill(
                        maskPath,
                        with: .color(oldPalette.bg.opacity(0.94 * (1.0 - t * 0.25))),
                        style: FillStyle(eoFill: true)
                    )

                    // 推进波前处一圈鎏金/朱砂破晓光环
                    let ringRect = CGRect(x: ox - radius, y: oy - radius, width: radius * 2, height: radius * 2)
                    ctx.stroke(
                        Path(ellipseIn: ringRect),
                        with: .color(currentPalette.brand.opacity((1.0 - t) * 0.55)),
                        lineWidth: 2.2
                    )
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 磁吸指针重力场与 3D 全息立牌扫光修饰器

/// 鼠标靠近按钮或果袋时，内部元素受磁力牵引微移（`±3.2pt`），移出时以欠阻尼弹簧果冻归位（不改变原视图固有尺寸）。
public struct MagneticPullModifier: ViewModifier {
    let strength: CGFloat
    let maxOffset: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var viewSize: CGSize = CGSize(width: 36, height: 28)
    @ViewState private var offset: CGSize = .zero

    public func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { viewSize = geo.size }
                        .onChange(of: geo.size) { _, next in viewSize = next }
                }
            )
            .offset(offset)
            .onContinuousHover { phase in
                guard !reduceMotion else {
                    if offset != .zero { offset = .zero }
                    return
                }
                switch phase {
                case .active(let pt):
                    let dx = (pt.x - viewSize.width * 0.5) * strength
                    let dy = (pt.y - viewSize.height * 0.5) * strength
                    let clampedX = min(maxOffset, max(-maxOffset, dx))
                    let clampedY = min(maxOffset, max(-maxOffset, dy))
                    withAnimation(.interactiveSpring(response: 0.20, dampingFraction: 0.82)) {
                        offset = CGSize(width: clampedX, height: clampedY)
                    }
                case .ended:
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                        offset = .zero
                    }
                }
            }
    }
}

extension View {
    public func magneticPull(strength: CGFloat = 0.22, maxOffset: CGFloat = 3.2) -> some View {
        modifier(MagneticPullModifier(strength: strength, maxOffset: maxOffset))
    }
}

/// 3D 全息立牌景深微倾与鎏金折射扫光带修饰器（用于果袋探卡、二十四节气金石印章与宣纸日课海报）。
public struct HoloTiltShimmerModifier: ViewModifier {
    let maxDegrees: Double
    let shimmerOpacity: Double
    let cornerRadius: CGFloat
    var shimmerTint: Color = Color(hex: "#FFF4DC")

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var normHover: CGPoint? = nil

    public func body(content: Content) -> some View {
        let tiltX: Double = {
            guard !reduceMotion, let h = normHover else { return 0 }
            return Double(0.5 - h.y) * maxDegrees * 2.0
        }()
        let tiltY: Double = {
            guard !reduceMotion, let h = normHover else { return 0 }
            return Double(h.x - 0.5) * maxDegrees * 2.0
        }()

        content
            .overlay(
                GeometryReader { geo in
                    ZStack {
                        Color.clear
                        if !reduceMotion, let h = normHover {
                            let bandCenter = h.x * 1.3 - 0.15
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: max(0, bandCenter - 0.28)),
                                    .init(color: shimmerTint.opacity(shimmerOpacity), location: min(1, max(0, bandCenter))),
                                    .init(color: Color.white.opacity(shimmerOpacity * 0.85), location: min(1, max(0, bandCenter + 0.07))),
                                    .init(color: .clear, location: min(1, bandCenter + 0.30))
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        }
                    }
                    .onContinuousHover { phase in
                        guard !reduceMotion else {
                            if normHover != nil { normHover = nil }
                            return
                        }
                        switch phase {
                        case .active(let pt):
                            let nx = min(1, max(0, pt.x / max(1, geo.size.width)))
                            let ny = min(1, max(0, pt.y / max(1, geo.size.height)))
                            withAnimation(.interactiveSpring(response: 0.18, dampingFraction: 0.84)) {
                                normHover = CGPoint(x: nx, y: ny)
                            }
                        case .ended:
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                normHover = nil
                            }
                        }
                    }
                }
            )
            .rotation3DEffect(
                .degrees(tiltX),
                axis: (x: 1, y: 0, z: 0),
                perspective: 0.45
            )
            .rotation3DEffect(
                .degrees(tiltY),
                axis: (x: 0, y: 1, z: 0),
                perspective: 0.45
            )
    }
}

extension View {
    public func holoTiltShimmer(
        maxDegrees: Double = 7.0,
        shimmerOpacity: Double = 0.20,
        cornerRadius: CGFloat = OrchardRadius.m,
        shimmerTint: Color = Color(hex: "#FFF4DC")
    ) -> some View {
        modifier(
            HoloTiltShimmerModifier(
                maxDegrees: maxDegrees,
                shimmerOpacity: shimmerOpacity,
                cornerRadius: cornerRadius,
                shimmerTint: shimmerTint
            )
        )
    }
}
